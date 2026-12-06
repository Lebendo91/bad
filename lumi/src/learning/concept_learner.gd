class_name ConceptLearner
extends RefCounted
## Concepts appris en ligne dans l'espace d'apparence (14 caractéristiques de Features).
##
## Chaque concept est un prototype : nombre d'observations n, moyenne et somme des carrés des
## écarts (Welford) par caractéristique. La variance utilisée est « rétrécie » vers un a priori :
##   σ² = max((M2 + k·σp²) / (n + k), σmin²)
## La distance d'un percept à un concept est la moyenne, sur les caractéristiques, des carrés
## des écarts standardisés (≈ 1 pour un membre typique). Le seuil de création est donc
## ADAPTATIF : en unités brutes, le rayon d'acceptation suit la dispersion apprise de chaque
## concept (étroit pour une sorte homogène, large pour une sorte variable).
## - observe(f) : reconnaît puis met à jour le concept le plus proche, ou crée un concept
##   nouveau si le percept est trop loin de tous (d² > new_threshold) ;
## - toutes les merge_every observations, fusionne les concepts devenus trop proches ;
## - les noms (donnés par le propriétaire) suivent les fusions (redirection des identifiants).

const VERSION := 1
const FORMAT := "lumi.concepts"

var dim := 14
var new_threshold := 3.0        ## d² au-delà duquel un percept crée un concept
var merge_threshold := 1.0      ## d² entre prototypes en deçà duquel deux concepts fusionnent
var prior_sd := 0.06            ## écart type a priori d'une caractéristique
var min_sd := 0.02              ## plancher (bruit de perception)
var prior_strength := 3.0       ## poids de l'a priori, en observations
var merge_every := 50
var max_concepts := 256
var observations := 0

var _concepts := {}             ## id (int) -> {"n": float, "mean": PackedFloat32Array, "m2": PackedFloat32Array, "name": String, "born": int}
var _next_id := 1
var _names := {}                ## nom normalisé -> id
var _redirect := {}             ## id absorbé -> id survivant


func _init(p_dim := 14) -> void:
	dim = p_dim


# --- Reconnaissance -----------------------------------------------------------------------------

## Sans apprentissage. {concept_id (−1 si inconnu), confidence (0..1), distance (d²), nearest}
func recognize(f: PackedFloat32Array) -> Dictionary:
	var best := -1
	var best_d := INF
	var dists := {}
	for id in _concepts:
		var d2 := distance(f, id)
		dists[id] = d2
		if d2 < best_d:
			best_d = d2
			best = id
	if best < 0:
		return {"concept_id": -1, "confidence": 0.0, "distance": INF, "nearest": -1}
	var known := best_d <= new_threshold
	return {"concept_id": best if known else -1, "confidence": _confidence(best, best_d, dists) if known else 0.0,
		"distance": best_d, "nearest": best}


## Reconnaît et apprend : met à jour le concept reconnu ou en crée un.
## {concept_id, confidence (avant mise à jour), distance, created: bool, merged: int}
func observe(f: PackedFloat32Array) -> Dictionary:
	observations += 1
	var r := recognize(f)
	var cid: int = r["concept_id"]
	var created := false
	if cid < 0:
		cid = _create(f)
		created = true
	else:
		_update(cid, f)
	var merged := 0
	if merge_every > 0 and observations % merge_every == 0:
		merged = merge_close()
		cid = resolve(cid)
	return {"concept_id": cid, "confidence": r["confidence"], "distance": r["distance"],
		"created": created, "merged": merged}


## d² : moyenne des carrés des écarts standardisés au prototype.
func distance(f: PackedFloat32Array, id: int) -> float:
	var c: Dictionary = _concepts.get(resolve(id), {})
	if c.is_empty():
		return INF
	var mean: PackedFloat32Array = c["mean"]
	var m2: PackedFloat32Array = c["m2"]
	var n := float(c["n"])
	var prior := prior_strength * prior_sd * prior_sd
	var floor2 := min_sd * min_sd
	var s := 0.0
	for i in dim:
		var x := f[i] if i < f.size() else 0.0
		var v := maxf((m2[i] + prior) / (n + prior_strength), floor2)
		s += (x - mean[i]) * (x - mean[i]) / v
	return s / float(dim)


## Confiance : qualité de l'appariement × absence d'ambiguïté × maturité du concept.
func _confidence(best: int, best_d: float, dists: Dictionary) -> float:
	var match_q := exp(-1.5 * maxf(best_d - 1.0, 0.0) / maxf(new_threshold - 1.0, 0.1))
	var z := 0.0
	for id in dists:
		z += exp(-0.5 * float(dim) * minf(float(dists[id]) - best_d, 50.0))
	var unambiguous := 1.0 / maxf(z, 1.0)
	var n := float(_concepts[best]["n"])
	var maturity := n / (n + 2.0)
	return clampf(match_q * unambiguous * maturity, 0.0, 1.0)


# --- Apprentissage ------------------------------------------------------------------------------

func _create(f: PackedFloat32Array) -> int:
	if _concepts.size() >= max_concepts:
		_prune()
	var id := _next_id
	_next_id += 1
	var mean := PackedFloat32Array()
	mean.resize(dim)
	for i in dim:
		mean[i] = f[i] if i < f.size() else 0.0
	var m2 := PackedFloat32Array()
	m2.resize(dim)
	m2.fill(0.0)
	_concepts[id] = {"n": 1.0, "mean": mean, "m2": m2, "name": "", "born": observations}
	return id


func _update(id: int, f: PackedFloat32Array) -> void:
	var c: Dictionary = _concepts[id]
	var n := float(c["n"]) + 1.0
	var mean: PackedFloat32Array = c["mean"]
	var m2: PackedFloat32Array = c["m2"]
	for i in dim:
		var x := f[i] if i < f.size() else 0.0
		var delta := x - mean[i]
		mean[i] += delta / n
		m2[i] += delta * (x - mean[i])
	c["n"] = n


## Fusionne les paires de concepts proches. Renvoie le nombre de fusions.
func merge_close() -> int:
	var merged := 0
	var again := true
	while again:
		again = false
		var ids := _concepts.keys()
		var best_pair := []
		var best_d := merge_threshold
		for a in ids.size():
			for b in range(a + 1, ids.size()):
				var d2 := _proto_distance(ids[a], ids[b])
				if d2 < best_d:
					best_d = d2
					best_pair = [ids[a], ids[b]]
		if not best_pair.is_empty():
			_merge(best_pair[0], best_pair[1])
			merged += 1
			again = true
	return merged


## Distance entre deux prototypes (écarts standardisés par la variance cumulée).
func _proto_distance(a: int, b: int) -> float:
	var ca: Dictionary = _concepts[a]
	var cb: Dictionary = _concepts[b]
	var prior := prior_strength * prior_sd * prior_sd
	var floor2 := min_sd * min_sd
	var s := 0.0
	for i in dim:
		var va := maxf((ca["m2"][i] + prior) / (float(ca["n"]) + prior_strength), floor2)
		var vb := maxf((cb["m2"][i] + prior) / (float(cb["n"]) + prior_strength), floor2)
		var dm: float = ca["mean"][i] - cb["mean"][i]
		s += dm * dm / (va + vb)
	return s / float(dim)


## Le concept le plus observé absorbe l'autre (statistiques combinées, noms conservés).
func _merge(a: int, b: int) -> void:
	var keep := a
	var gone := b
	if float(_concepts[b]["n"]) > float(_concepts[a]["n"]):
		keep = b
		gone = a
	var ck: Dictionary = _concepts[keep]
	var cg: Dictionary = _concepts[gone]
	var nk := float(ck["n"])
	var ng := float(cg["n"])
	var n := nk + ng
	var mk: PackedFloat32Array = ck["mean"]
	var mg: PackedFloat32Array = cg["mean"]
	var m2k: PackedFloat32Array = ck["m2"]
	var m2g: PackedFloat32Array = cg["m2"]
	for i in dim:
		var delta := mg[i] - mk[i]
		mk[i] += delta * ng / n
		m2k[i] += m2g[i] + delta * delta * nk * ng / n
	ck["n"] = n
	if str(ck["name"]) == "" and str(cg["name"]) != "":
		ck["name"] = cg["name"]
	for nm in _names:
		if int(_names[nm]) == gone:
			_names[nm] = keep
	_concepts.erase(gone)
	_redirect[gone] = keep
	for old in _redirect:
		if int(_redirect[old]) == gone:
			_redirect[old] = keep


## Mémoire pleine : oublie le concept anonyme le moins observé.
func _prune() -> void:
	var worst := -1
	var worst_n := INF
	for id in _concepts:
		var c: Dictionary = _concepts[id]
		if str(c["name"]) == "" and float(c["n"]) < worst_n:
			worst_n = float(c["n"])
			worst = id
	if worst >= 0:
		_concepts.erase(worst)


# --- Noms ----------------------------------------------------------------------------------------

## Attache un nom (appris du propriétaire) à un concept. Un nom ne désigne qu'un concept.
func set_name(id: int, name: String) -> bool:
	var cid := resolve(id)
	var key := _norm(name)
	if not _concepts.has(cid) or key == "":
		return false
	if _names.has(key) and _concepts.has(int(_names[key])) and int(_names[key]) != cid:
		var other: Dictionary = _concepts[int(_names[key])]
		if _norm(str(other["name"])) == key:
			other["name"] = ""
	_names[key] = cid
	_concepts[cid]["name"] = name.strip_edges()
	return true


## Nom du concept ("" si anonyme).
func name_of(id: int) -> String:
	var cid := resolve(id)
	return str(_concepts[cid]["name"]) if _concepts.has(cid) else ""


## Identifiant du concept qui porte ce nom ; −1 si inconnu.
func id_by_name(name: String) -> int:
	var key := _norm(name)
	if not _names.has(key):
		return -1
	var cid := resolve(int(_names[key]))
	return cid if _concepts.has(cid) else -1


func _norm(name: String) -> String:
	return name.strip_edges().to_lower()


# --- Accès ---------------------------------------------------------------------------------------

## Suit les redirections laissées par les fusions.
func resolve(id: int) -> int:
	var cid := id
	var guard := 0
	while _redirect.has(cid) and guard < 64:
		cid = int(_redirect[cid])
		guard += 1
	return cid


func has_concept(id: int) -> bool:
	return _concepts.has(resolve(id))


func concept_ids() -> Array:
	var ids := _concepts.keys()
	ids.sort()
	return ids


func size() -> int:
	return _concepts.size()


func count(id: int) -> int:
	var cid := resolve(id)
	return int(_concepts[cid]["n"]) if _concepts.has(cid) else 0


func prototype(id: int) -> PackedFloat32Array:
	var cid := resolve(id)
	return (_concepts[cid]["mean"] as PackedFloat32Array).duplicate() if _concepts.has(cid) else PackedFloat32Array()


## Écart type effectif par caractéristique.
func spread(id: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var cid := resolve(id)
	if not _concepts.has(cid):
		return out
	var c: Dictionary = _concepts[cid]
	var prior := prior_strength * prior_sd * prior_sd
	for i in dim:
		out.append(sqrt(maxf((c["m2"][i] + prior) / (float(c["n"]) + prior_strength), min_sd * min_sd)))
	return out


# --- Sérialisation ----------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var cs := []
	for id in concept_ids():
		var c: Dictionary = _concepts[id]
		cs.append({"id": id, "n": c["n"], "mean": Array(c["mean"]), "m2": Array(c["m2"]),
			"name": c["name"], "born": c["born"]})
	var red := {}
	for k in _redirect:
		red[str(k)] = _redirect[k]
	return {"format": FORMAT, "version": VERSION, "dim": dim, "new_threshold": new_threshold,
		"merge_threshold": merge_threshold, "prior_sd": prior_sd, "min_sd": min_sd,
		"prior_strength": prior_strength, "merge_every": merge_every, "max_concepts": max_concepts,
		"observations": observations, "next_id": _next_id, "concepts": cs, "names": _names.duplicate(),
		"redirect": red}


static func from_dict(d: Dictionary) -> ConceptLearner:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return null
	var c := ConceptLearner.new(int(d.get("dim", 14)))
	c.new_threshold = float(d.get("new_threshold", c.new_threshold))
	c.merge_threshold = float(d.get("merge_threshold", c.merge_threshold))
	c.prior_sd = float(d.get("prior_sd", c.prior_sd))
	c.min_sd = float(d.get("min_sd", c.min_sd))
	c.prior_strength = float(d.get("prior_strength", c.prior_strength))
	c.merge_every = int(d.get("merge_every", c.merge_every))
	c.max_concepts = int(d.get("max_concepts", c.max_concepts))
	c.observations = int(d.get("observations", 0))
	c._next_id = int(d.get("next_id", 1))
	for e in d.get("concepts", []):
		var mean := PackedFloat32Array(e.get("mean", []))
		var m2 := PackedFloat32Array(e.get("m2", []))
		if mean.size() != c.dim or m2.size() != c.dim:
			return null
		c._concepts[int(e["id"])] = {"n": float(e.get("n", 1.0)), "mean": mean, "m2": m2,
			"name": str(e.get("name", "")), "born": int(e.get("born", 0))}
	var names: Dictionary = d.get("names", {})
	for k in names:
		c._names[str(k)] = int(names[k])
	var red: Dictionary = d.get("redirect", {})
	for k in red:
		c._redirect[int(str(k))] = int(red[k])
	return c
