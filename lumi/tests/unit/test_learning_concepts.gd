extends LumiTest
## Apprentissage : concepts en ligne (ConceptLearner) sur 6 sortes d'objets aux apparences
## bruitées (variation d'instance + bruit de perception). Pureté, noms conservés, fusion,
## rechargement JSON.

## Apparence de base (format EntityFactory._look) et dispersion des couleurs de la sorte.
var KINDS := {
	"balle": [Color(0.86, 0.36, 0.33), Color(0.98, 0.96, 0.9), 0.13, 1.0, 0.0, 0.0, 0.0, 0.45, 0.0, 0.0, 0.03],
	"caillou": [Color(0.62, 0.6, 0.58), Color(0.55, 0.53, 0.51), 0.06, 0.75, 0.15, 0.4, 0.0, 0.25, 0.0, 0.0, 0.06],
	"pomme": [Color(0.86, 0.36, 0.33), Color(0.55, 0.7, 0.4), 0.06, 0.95, 0.05, 0.05, 0.0, 0.6, 0.0, 0.0, 0.03],
	"pomme de pin": [Color(0.45, 0.32, 0.22), Color(0.65, 0.5, 0.35), 0.06, 0.5, 0.6, 0.0, 0.5, 0.0, 0.0, 0.0, 0.03],
	"coquillage": [Color(0.98, 0.8, 0.7), Color(0.99, 0.97, 0.93), 0.045, 0.6, 0.1, 0.6, 0.0, 0.7, 0.0, 0.0, 0.03],
	"marguerite": [Color(0.98, 0.98, 0.95), Color(0.98, 0.85, 0.4), 0.3, 0.5, 0.65, 0.1, 0.1, 0.05, 1.0, 0.0, 0.03],
}


func run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	var cl := ConceptLearner.new()
	var t0 := Time.get_ticks_usec()
	for o in _stream(rng, 60):
		cl.observe(o[1])
	var learn_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	# Le propriétaire nomme ce que Lumi regarde.
	for k in KINDS:
		var cid: int = cl.recognize(_observe(k, rng.randi() % 1000, rng))["concept_id"]
		check(cl.set_name(cid, k), "nom « %s » attaché au concept %d" % [k, cid])
	# L'apprentissage continue (fusions comprises).
	for o in _stream(rng, 40):
		cl.observe(o[1])
	var stats := _evaluate(cl, rng)
	check(stats["purity"] >= 0.9, "pureté %.1f %% sur 300 percepts nouveaux (%d concepts pour 6 sortes ; apprentissage de 360 percepts en %.1f ms)" % [100.0 * stats["purity"], cl.size(), learn_ms])
	check(cl.size() >= 6 and cl.size() <= 9, "nombre de concepts raisonnable (%d)" % cl.size())
	check(stats["named"] >= 0.9, "noms conservés : %.1f %% des percepts reconnus sous le bon nom" % (100.0 * stats["named"]))
	var all_names := true
	for k in KINDS:
		all_names = all_names and cl.id_by_name(k) >= 0 and cl.name_of(cl.id_by_name(k)) == k
	check(all_names and cl.id_by_name(" POMME ") == cl.id_by_name("pomme") and cl.id_by_name("licorne") == -1, "id_by_name / name_of cohérents (casse et espaces ignorés)")
	var typical := cl.recognize(_observe("pomme", 7, rng))
	check(typical["concept_id"] == cl.id_by_name("pomme") and typical["confidence"] > 0.5, "pomme typique reconnue avec confiance %.2f" % typical["confidence"])
	var alien := cl.recognize(Features.appearance({"c1": Color(0.2, 0.9, 0.95), "c2": Color(0.9, 0.2, 0.9),
		"size": 1.5, "round": 0.1, "elong": 0.2, "flat": 0.9, "fuzzy": 0.9, "shiny": 0.9, "glow": 1.0}))
	check(alien["concept_id"] == -1 and alien["confidence"] == 0.0, "objet jamais vu : inconnu (d² = %.0f)" % alien["distance"])
	_test_merge()
	# Rechargement JSON.
	var r := ConceptLearner.from_dict(JSON.parse_string(JSON.stringify(cl.to_dict())))
	var same := r != null
	if r:
		for i in 50:
			var k: String = KINDS.keys()[i % 6]
			var f := _observe(k, 500 + i, rng)
			var a := cl.recognize(f)
			var b := r.recognize(f)
			same = same and a["concept_id"] == b["concept_id"] and absf(a["confidence"] - b["confidence"]) < 1.0e-5
		same = same and r.id_by_name("marguerite") == cl.id_by_name("marguerite") and r.name_of(cl.id_by_name("balle")) == "balle"
	check(same, "rechargement JSON : mêmes reconnaissances, mêmes noms")


func _observe(k: String, idx: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b: Array = KINDS[k]
	var inst := RandomNumberGenerator.new()
	inst.seed = MathX.seed_from(k, idx)
	var csd: float = b[10]
	var j := func(v: float, sd: float) -> float: return clampf(v + MathX.gauss(inst, 0.0, sd), 0.0, 1.0)
	var c1: Color = b[0]
	var c2: Color = b[1]
	var look := {"c1": Color(j.call(c1.r, csd), j.call(c1.g, csd), j.call(c1.b, csd)),
		"c2": Color(j.call(c2.r, csd), j.call(c2.g, csd), j.call(c2.b, csd)),
		"size": float(b[2]) * exp(MathX.gauss(inst, 0.0, 0.1)), "round": j.call(b[3], 0.03),
		"elong": j.call(b[4], 0.03), "flat": j.call(b[5], 0.03), "fuzzy": j.call(b[6], 0.03),
		"shiny": j.call(b[7], 0.03), "rooted": b[8], "glow": b[9]}
	var a := Features.appearance(look)
	for i in a.size():
		a[i] = clampf(a[i] + MathX.gauss(rng, 0.0, 0.02), 0.0, 1.0)   # bruit de perception
	return a


## n percepts par sorte (instances 0..19), mélangés : [[sorte, apparence], ...]
func _stream(rng: RandomNumberGenerator, n: int) -> Array:
	var out := []
	for k in KINDS:
		for i in n:
			out.append([k, _observe(k, rng.randi() % 20, rng)])
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


func _evaluate(cl: ConceptLearner, rng: RandomNumberGenerator) -> Dictionary:
	var table := {}
	var named := 0
	var n := 0
	for k in KINDS:
		for i in 50:
			var cid: int = cl.recognize(_observe(k, 100 + i, rng))["concept_id"]
			if not table.has(cid):
				table[cid] = {}
			table[cid][k] = int(table[cid].get(k, 0)) + 1
			if cid >= 0 and cl.name_of(cid) == k:
				named += 1
			n += 1
	var pure := 0
	for cid in table:
		if cid < 0:
			continue
		var best := 0
		for k in table[cid]:
			best = maxi(best, int(table[cid][k]))
		pure += best
	return {"purity": float(pure) / float(n), "named": float(named) / float(n)}


## Fusion : statistiques combinées, noms et identifiants redirigés vers le survivant.
func _test_merge() -> void:
	var cl := ConceptLearner.new()
	cl.merge_every = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var a := PackedFloat32Array()
	var b := PackedFloat32Array()
	for i in 14:
		a.append(0.3)
		b.append(0.3 if i > 2 else 0.6)
	var ida := -1
	var idb := -1
	for i in 12:
		var fa := a.duplicate()
		var fb := b.duplicate()
		for k in 14:
			fa[k] += MathX.gauss(rng, 0.0, 0.01)
			fb[k] += MathX.gauss(rng, 0.0, 0.01)
		ida = cl.observe(fa)["concept_id"]
		if i < 4:
			idb = cl.observe(fb)["concept_id"]
	check(cl.size() == 2 and ida != idb, "deux concepts distincts avant fusion")
	cl.set_name(ida, "galet")
	cl.set_name(idb, "galet clair")
	cl.merge_threshold = 1000.0
	var merged := cl.merge_close()
	var keep := cl.id_by_name("galet")
	check(merged == 1 and cl.size() == 1 and keep == ida and cl.count(keep) == 16, "fusion : le concept le plus observé absorbe l'autre (16 observations)")
	check(cl.resolve(idb) == ida and cl.id_by_name("galet clair") == ida and cl.name_of(idb) == "galet", "après fusion, l'ancien identifiant et les deux noms mènent au survivant")
