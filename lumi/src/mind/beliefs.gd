class_name Beliefs
extends RefCounted
## Ce que Lumi CROIT du monde : instances d'objets perçues, concepts, carte, lieux, événements
## récents, focus d'attention. Tout y arrive par la perception (apparence bruitée, positions
## bruitées, sons, sensations du corps) ou par l'expérience ; rien n'est lu de la vérité du monde.
##
## Instance : {key, concept_id, features: PackedFloat32Array, pos: Vector3, first_seen, last_seen,
##   seen_count, visible: bool, conf, novelty, last_interaction, notes: Dictionary}
##   + champs de suivi : concept_conf, pos_sd, feat_sd, dist, gone (attendue mais absente),
##   last_moved. L'identité d'instance (clé) est une simplification assumée du suivi d'objet
##   (voir Perception).
## Événement : {id, t, type, key, pos, salience, data} (file bornée à MAX_EVENTS).

const FORMAT := "lumi.beliefs"
const VERSION := 1
const MAX_EVENTS := 160
const PLACE_MERGE_DIST := 4.0       ## m : un lieu du même type plus proche est le même lieu
const NOVELTY_DECAY := 0.985        ## par observation nette (≈ 0,47 après 50 observations)
const NOVELTY_INTERACT := 0.8       ## par interaction
const POS_SD_FLOOR := 0.03
const FEAT_SD_FLOOR := 0.01
const MOVE_MIN := 0.5               ## m : déplacement minimal pour « moved »
const CHANGE_MIN := 0.18            ## écart d'apparence minimal pour « changed »
const CHANGE_STREAK := 2            ## observations nettes consécutives pour confirmer un changement

var instances: Dictionary = {}
var concepts: ConceptLearner
var map: CognitiveMap
var places: Array = []              ## {id, name, pos: Vector3, kind, visits, valence}
var focus_key := ""                 ## objet d'attention (tenu, regardé, manipulé récemment)
var focus_time := 0.0
var events: Array = []              ## file bornée, ordre chronologique
var self_pos := Vector3.ZERO        ## où Lumi se sent être (mis à jour par la perception)
## Source de temps facultative (tests) ; sinon SimClock.world_time.
var time_source := Callable()

var _next_place_id := 1
var _next_event_id := 1
var _visible := {}                  ## clés visibles au dernier tick


func _init() -> void:
	concepts = ConceptLearner.new()
	map = CognitiveMap.new()


func now() -> float:
	if time_source.is_valid():
		return float(time_source.call())
	var clock := _autoload("SimClock")
	return float(clock.get("world_time")) if clock else 0.0


## Autoload par son nom, résolu à l'exécution (les scripts lancés par -s sont compilés avant
## l'enregistrement des autoloads).
static func _autoload(name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(name) if tree and tree.root else null


# --- Requêtes (§9) ------------------------------------------------------------------------------

## Instances visibles au dernier tick, de la plus proche à la plus lointaine.
func visible_instances() -> Array:
	var out := []
	for key in _visible:
		var inst: Dictionary = instances.get(key, {})
		if not inst.is_empty() and inst["visible"]:
			out.append(inst)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return out


## Instances crues présentes (non « disparues »), vues depuis au plus `max_age_s` secondes.
func known_instances(max_age_s := INF) -> Array:
	var out := []
	var t := now()
	for inst in instances.values():
		if not inst["gone"] and t - float(inst["last_seen"]) <= max_age_s:
			out.append(inst)
	return out


func instance(key: String) -> Dictionary:
	return instances.get(key, {})


func add_event(type: String, key: String, pos: Vector3, salience: float, data := {}) -> void:
	events.append({"id": _next_event_id, "t": now(), "type": type, "key": key, "pos": pos,
		"salience": clampf(salience, 0.0, 1.0), "data": data})
	_next_event_id += 1
	while events.size() > MAX_EVENTS:
		events.pop_front()


## Événements des `window_s` dernières secondes, dans l'ordre chronologique.
func recent_events(window_s: float) -> Array:
	var out := []
	var t0 := now() - window_s
	for e in events:
		if float(e["t"]) >= t0:
			out.append(e)
	return out


## Événements postérieurs à l'identifiant `id` (pour les consommer une seule fois).
func events_after(id: int) -> Array:
	var out := []
	for e in events:
		if int(e["id"]) > id:
			out.append(e)
	return out


func last_event_id() -> int:
	return _next_event_id - 1


func instances_of_concept(cid: int) -> Array:
	var out := []
	if cid < 0:
		return out
	var target := concepts.resolve(cid) if concepts else cid
	for inst in instances.values():
		var c := int(inst["concept_id"])
		if c >= 0 and (concepts.resolve(c) if concepts else c) == target:
			out.append(inst)
	return out


## Instance crue présente la plus proche de `pos` qui satisfait `filter` (facultatif) ; {} sinon.
func nearest_known(pos: Vector3, filter: Callable) -> Dictionary:
	var best := {}
	var best_d := INF
	for inst in instances.values():
		if inst["gone"]:
			continue
		if filter.is_valid() and not filter.call(inst):
			continue
		var p: Vector3 = inst["pos"]
		var d := Vector2(p.x - pos.x, p.z - pos.z).length_squared()
		if d < best_d:
			best_d = d
			best = inst
	return best


## Crée un lieu, ou renforce le lieu du même type à moins de PLACE_MERGE_DIST (visites + 1,
## nom remplacé s'il est donné).
func add_place(name: String, kind: String, pos: Vector3) -> Dictionary:
	for p in places:
		var pp: Vector3 = p["pos"]
		if p["kind"] == kind and Vector2(pp.x - pos.x, pp.z - pos.z).length() < PLACE_MERGE_DIST:
			p["visits"] = int(p["visits"]) + 1
			if name != "":
				p["name"] = name
			return p
	var place := {"id": _next_place_id, "name": name, "pos": pos, "kind": kind, "visits": 1, "valence": 0.0}
	_next_place_id += 1
	places.append(place)
	return place


func nearest_place(pos: Vector3, kind := "") -> Dictionary:
	var best := {}
	var best_d := INF
	for p in places:
		if kind != "" and p["kind"] != kind:
			continue
		var pp: Vector3 = p["pos"]
		var d := Vector2(pp.x - pos.x, pp.z - pos.z).length_squared()
		if d < best_d:
			best_d = d
			best = p
	return best


func set_focus(key: String) -> void:
	focus_key = key
	focus_time = now()


# --- Mise à jour par la perception -----------------------------------------------------------------

## Intègre une observation d'une instance. `features` vide = position seule (observation
## répétée sans nouvel échantillon d'apparence). `clear` = observation nette (assez proche,
## assez éclairée) : seule une observation nette fait baisser la nouveauté et peut révéler un
## changement d'apparence. `follow` = suivi continu (objet tenu) : pas d'événement de déplacement.
## Renvoie {instance, new, moved (m, 0 sinon), from: Vector3, changed, was_gone}.
func observe(key: String, pos: Vector3, pos_sd: float, features: PackedFloat32Array, feat_sd: float,
		conf: float, clear: bool, dist := 0.0, follow := false) -> Dictionary:
	var t := now()
	var res := {"new": false, "moved": 0.0, "from": pos, "changed": false, "was_gone": false}
	var inst: Dictionary = instances.get(key, {})
	_visible[key] = true
	if inst.is_empty():
		inst = {"key": key, "concept_id": -1, "concept_conf": 0.0, "features": features.duplicate(),
			"feat_sd": maxf(feat_sd, FEAT_SD_FLOOR), "pos": pos, "pos_sd": maxf(pos_sd, POS_SD_FLOOR),
			"first_seen": t, "last_seen": t, "seen_count": 1, "visible": true, "conf": conf,
			"novelty": 1.0, "last_interaction": 0.0, "notes": {}, "gone": false, "dist": dist,
			"last_moved": 0.0, "change_streak": 0}
		instances[key] = inst
		res["new"] = true
		res["instance"] = inst
		return res
	res["instance"] = inst
	res["was_gone"] = inst["gone"]
	# Position : déplacement franc (au-delà du bruit attendu) ou fusion pondérée (Kalman isotrope).
	var prev: Vector3 = inst["pos"]
	var psd := float(inst["pos_sd"])
	var d := Vector2(pos.x - prev.x, pos.z - prev.z).length()
	var tol := MOVE_MIN + 2.5 * sqrt(pos_sd * pos_sd + psd * psd)
	if follow:
		inst["pos"] = pos
		inst["pos_sd"] = maxf(pos_sd, POS_SD_FLOOR)
	elif d > tol:
		res["moved"] = d
		res["from"] = prev
		inst["pos"] = pos
		inst["pos_sd"] = maxf(pos_sd, POS_SD_FLOOR)
		inst["last_moved"] = t
	else:
		var w0 := 1.0 / (psd * psd)
		var w1 := 1.0 / maxf(pos_sd * pos_sd, 1e-6)
		inst["pos"] = (prev * w0 + pos * w1) / (w0 + w1)
		inst["pos_sd"] = maxf(sqrt(1.0 / (w0 + w1)), POS_SD_FLOOR)
	# Apparence.
	if not features.is_empty():
		var mean: PackedFloat32Array = inst["features"]
		var fsd := float(inst["feat_sd"])
		if mean.size() != features.size():
			inst["features"] = features.duplicate()
			inst["feat_sd"] = maxf(feat_sd, FEAT_SD_FLOOR)
		else:
			var diff := 0.0
			for i in features.size():
				diff = maxf(diff, absf(features[i] - mean[i]))
			var thr := CHANGE_MIN + 4.0 * sqrt(feat_sd * feat_sd + fsd * fsd)
			if clear and diff > thr:
				inst["change_streak"] = int(inst["change_streak"]) + 1
			else:
				inst["change_streak"] = 0
			if int(inst["change_streak"]) >= CHANGE_STREAK:
				res["changed"] = true
				inst["change_streak"] = 0
				inst["features"] = features.duplicate()
				inst["feat_sd"] = maxf(feat_sd, FEAT_SD_FLOOR)
			elif int(inst["change_streak"]) == 0:
				var w0 := 1.0 / (fsd * fsd)
				var w1 := 1.0 / maxf(feat_sd * feat_sd, 1e-6)
				var k := w1 / (w0 + w1)
				for i in features.size():
					mean[i] += (features[i] - mean[i]) * k
				inst["feat_sd"] = maxf(sqrt(1.0 / (w0 + w1)), FEAT_SD_FLOOR)
	inst["last_seen"] = t
	inst["seen_count"] = int(inst["seen_count"]) + 1
	inst["visible"] = true
	inst["gone"] = false
	inst["conf"] = conf
	inst["dist"] = dist
	if clear:
		inst["novelty"] = float(inst["novelty"]) * NOVELTY_DECAY
	return res


## Concept reconnu pour une instance. Une nouvelle instance d'un concept déjà familier est
## moins nouvelle qu'un objet d'une sorte jamais vue.
func set_concept(key: String, concept_id: int, confidence: float, created: bool) -> void:
	var inst: Dictionary = instances.get(key, {})
	if inst.is_empty():
		return
	inst["concept_id"] = concept_id
	inst["concept_conf"] = confidence
	if not created and int(inst["seen_count"]) <= 3:
		inst["novelty"] = minf(float(inst["novelty"]), 1.0 - 0.5 * clampf(confidence, 0.0, 1.0))


## Fin d'un tick de perception : ce qui n'a pas été perçu n'est plus visible.
func end_observations(perceived: Dictionary) -> void:
	for key in _visible.keys():
		if not perceived.has(key):
			_visible.erase(key)
			var inst: Dictionary = instances.get(key, {})
			if not inst.is_empty():
				inst["visible"] = false


## L'objet attendu n'est plus là où on le croyait.
func mark_gone(key: String) -> void:
	var inst: Dictionary = instances.get(key, {})
	if inst.is_empty():
		return
	inst["gone"] = true
	inst["visible"] = false
	_visible.erase(key)


## Une interaction avec l'objet (le toucher, le pousser…) l'habitue un peu plus.
func note_interaction(key: String) -> void:
	var inst: Dictionary = instances.get(key, {})
	if inst.is_empty():
		return
	inst["last_interaction"] = now()
	inst["novelty"] = float(inst["novelty"]) * NOVELTY_INTERACT


# --- Sérialisation -------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var keys := instances.keys()
	keys.sort()
	var inst_out := []
	for k in keys:
		var inst: Dictionary = instances[k]
		var o := {}
		for f in inst:
			o[f] = _enc(inst[f])
		inst_out.append(o)
	var places_out := []
	for p in places:
		places_out.append(_enc(p))
	var events_out := []
	for e in events:
		events_out.append(_enc(e))
	return {"format": FORMAT, "version": VERSION, "instances": inst_out, "places": places_out,
		"next_place_id": _next_place_id, "events": events_out, "next_event_id": _next_event_id,
		"focus_key": focus_key, "focus_time": focus_time, "self_pos": _enc(self_pos),
		"map": map.to_dict() if map else {}, "concepts": concepts.to_dict() if concepts else {}}


func from_dict(d: Dictionary) -> void:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return
	instances = {}
	_visible = {}
	for o in d.get("instances", []):
		var inst: Dictionary = _dec(o)
		inst["key"] = str(inst.get("key", ""))
		inst["concept_id"] = int(inst.get("concept_id", -1))
		inst["seen_count"] = int(inst.get("seen_count", 0))
		inst["change_streak"] = int(inst.get("change_streak", 0))
		inst["visible"] = bool(inst.get("visible", false))
		inst["gone"] = bool(inst.get("gone", false))
		if not (inst.get("features") is PackedFloat32Array):
			inst["features"] = PackedFloat32Array(inst.get("features", []))
		if not (inst.get("pos") is Vector3):
			inst["pos"] = Vector3.ZERO
		if not (inst.get("notes") is Dictionary):
			inst["notes"] = {}
		for f in ["concept_conf", "feat_sd", "pos_sd", "first_seen", "last_seen", "conf", "novelty",
				"last_interaction", "dist", "last_moved"]:
			inst[f] = float(inst.get(f, 0.0))
		if inst["key"] == "":
			continue
		instances[inst["key"]] = inst
		if inst["visible"]:
			_visible[inst["key"]] = true
	places = []
	for o in d.get("places", []):
		var p: Dictionary = _dec(o)
		p["id"] = int(p.get("id", 0))
		p["visits"] = int(p.get("visits", 0))
		p["valence"] = float(p.get("valence", 0.0))
		p["name"] = str(p.get("name", ""))
		p["kind"] = str(p.get("kind", ""))
		if not (p.get("pos") is Vector3):
			p["pos"] = Vector3.ZERO
		places.append(p)
	_next_place_id = int(d.get("next_place_id", places.size() + 1))
	events = []
	for o in d.get("events", []):
		var e: Dictionary = _dec(o)
		e["id"] = int(e.get("id", 0))
		e["t"] = float(e.get("t", 0.0))
		e["salience"] = float(e.get("salience", 0.0))
		e["type"] = str(e.get("type", ""))
		e["key"] = str(e.get("key", ""))
		if not (e.get("pos") is Vector3):
			e["pos"] = Vector3.ZERO
		if not (e.get("data") is Dictionary):
			e["data"] = {}
		events.append(e)
	_next_event_id = int(d.get("next_event_id", events.size() + 1))
	focus_key = str(d.get("focus_key", ""))
	focus_time = float(d.get("focus_time", 0.0))
	var sp: Variant = _dec(d.get("self_pos", null))
	self_pos = sp if sp is Vector3 else Vector3.ZERO
	if map == null:
		map = CognitiveMap.new()
	var md: Variant = d.get("map", {})
	if md is Dictionary and not (md as Dictionary).is_empty():
		map.from_dict(md)
	var cd: Variant = d.get("concepts", {})
	if cd is Dictionary and not (cd as Dictionary).is_empty():
		var c := ConceptLearner.from_dict(cd)
		concepts = c if c != null else ConceptLearner.new()


## Encodage compatible JSON (vecteurs et tableaux « Packed » balisés, aucun objet).
static func _enc(v: Variant) -> Variant:
	match typeof(v):
		TYPE_VECTOR3:
			return {"__v3": [v.x, v.y, v.z]}
		TYPE_VECTOR2:
			return {"__v2": [v.x, v.y]}
		TYPE_COLOR:
			return {"__col": [v.r, v.g, v.b, v.a]}
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			return {"__f32": Array(v)}
		TYPE_PACKED_VECTOR3_ARRAY:
			var a := []
			for p in v:
				a.append([p.x, p.y, p.z])
			return {"__pv3": a}
		TYPE_DICTIONARY:
			var o := {}
			for k in v:
				o[str(k)] = _enc(v[k])
			return o
		TYPE_ARRAY, TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_STRING_ARRAY:
			var a := []
			for x in v:
				a.append(_enc(x))
			return a
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(v)
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return null
	return v


static func _dec(v: Variant) -> Variant:
	if v is Dictionary:
		var dv: Dictionary = v
		if dv.size() == 1:
			if dv.has("__v3") and dv["__v3"] is Array and dv["__v3"].size() == 3:
				var a: Array = dv["__v3"]
				return Vector3(float(a[0]), float(a[1]), float(a[2]))
			if dv.has("__v2") and dv["__v2"] is Array and dv["__v2"].size() == 2:
				return Vector2(float(dv["__v2"][0]), float(dv["__v2"][1]))
			if dv.has("__col") and dv["__col"] is Array and dv["__col"].size() == 4:
				var c: Array = dv["__col"]
				return Color(float(c[0]), float(c[1]), float(c[2]), float(c[3]))
			if dv.has("__f32") and dv["__f32"] is Array:
				return PackedFloat32Array(dv["__f32"])
			if dv.has("__pv3") and dv["__pv3"] is Array:
				var out := PackedVector3Array()
				for p in dv["__pv3"]:
					out.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
				return out
		var o := {}
		for k in dv:
			o[k] = _dec(dv[k])
		return o
	if v is Array:
		var a := []
		for x in v:
			a.append(_dec(x))
		return a
	return v
