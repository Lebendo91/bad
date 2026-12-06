extends LumiTest
## Apprentissage : encodage des percepts (Features) et tampon de rejeu (ReplayBuffer).


func run() -> void:
	_test_appearance()
	_test_verbs_and_context()
	_test_features_spec()
	_test_replay_ring_reservoir()
	_test_replay_uniformity()
	_test_replay_snapshot_and_save()


func _test_appearance() -> void:
	# Même format que EntityFactory._look (pomme).
	var look := {"c1": Color(0.86, 0.36, 0.33), "c2": Color(0.55, 0.7, 0.4), "size": 0.06, "round": 0.95,
		"elong": 0.05, "flat": 0.05, "fuzzy": 0.0, "shiny": 0.6, "rooted": 0.0, "glow": 0.0}
	var a := Features.appearance(look)
	check(a.size() == Features.APPEARANCE_DIM, "apparence : 14 caractéristiques")
	check_near(a[0], 0.86, 1.0e-5, "c1.r")
	check_near(a[4], 0.7, 1.0e-5, "c2.g")
	check_near(a[7], 0.95, 1.0e-5, "rondeur")
	check_near(a[11], 0.6, 1.0e-5, "brillance")
	var inside := true
	for v in a:
		inside = inside and v >= 0.0 and v <= 1.0
	check(inside, "toutes les valeurs dans [0, 1]")
	check_near(Features.normalize_size(0.03), 0.0, 1.0e-6, "taille 3 cm -> 0")
	check_near(Features.normalize_size(0.3), 0.5, 1.0e-6, "taille 30 cm -> 0,5 (échelle log)")
	check_near(Features.normalize_size(3.0), 1.0, 1.0e-6, "taille 3 m -> 1")
	check_near(Features.normalize_size(20.0), 1.0, 1.0e-6, "taille bornée")
	check_near(Features.denormalize_size(0.5), 0.3, 1.0e-4, "taille réciproque")
	# Couleurs sous d'autres formes, clés absentes.
	var b := Features.appearance({"c1": [0.2, 0.4, 0.6], "c2": "ff0000", "elong": 1.7})
	check_near(b[2], 0.6, 1.0e-5, "couleur en tableau")
	check_near(b[3], 1.0, 1.0e-5, "couleur en texte hexadécimal")
	check(b[8] == 1.0 and b[13] == 0.0, "valeur bornée, clé absente -> 0")


func _test_verbs_and_context() -> void:
	# L'ordre des verbes doit être celui de WorldRules (contrat), sans que le module en dépende.
	var rules: Script = load("res://src/world/world_rules.gd")
	if rules != null and rules.get_script_constant_map().has("VERBS"):
		check(Array(rules.get_script_constant_map()["VERBS"]) == Features.VERBS, "ordre des verbes = WorldRules.VERBS")
		check(int(rules.get_script_constant_map().get("FX_COUNT", 10)) == 10, "10 effets (WorldRules.FX_COUNT)")
	else:
		print("  (WorldRules indisponible : comparaison des verbes sautée)")
	check(Features.VERBS.size() == Features.VERB_DIM, "13 verbes")
	var oh := Features.verb_onehot("eat")
	check(oh.size() == 13 and oh[7] == 1.0 and oh.count(1.0) == 1, "one-hot de « eat » (indice 7)")
	check(Features.verb_onehot("voler").count(0.0) == 13, "verbe inconnu -> zéros")
	var ctx := Features.context({"holding": "pomme_3", "container_full": false, "in_water": true,
		"near_water": 1.0, "night": 0.7})
	check(ctx == PackedFloat32Array([1.0, 0.0, 1.0, 1.0, 0.7]), "contexte : tient, récipient, dans l'eau, près de l'eau, nuit")
	check(Features.context({"holding": ""})[0] == 0.0, "mains vides (clé vide) -> 0")
	var x := Features.input({"size": 0.3, "glow": 1.0}, "pour", {"night": 1.0})
	check(x.size() == Features.INPUT_DIM and Features.INPUT_DIM == 32, "entrée complète : 32")
	check(Features.verb_of(x) == "pour" and x[Features.CONTEXT_OFFSET + 4] == 1.0 and x[13] == 1.0, "verbe et contexte retrouvés dans l'entrée")
	check(Features.appearance_of(x).size() == 14, "partie apparence extraite")


func _test_features_spec() -> void:
	var spec: Variant = JSON.parse_string(JSON.stringify(Features.to_dict()))
	check(Features.from_dict(spec), "encodage sauvegardé compatible (JSON)")
	var other: Dictionary = Features.to_dict()
	other["verbs"] = ["look", "sniff"]
	check(not Features.from_dict(other), "encodage différent détecté")


func _vec(a: float, n: int) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	for i in n:
		v.append(a)
	return v


func _test_replay_ring_reservoir() -> void:
	var rb := ReplayBuffer.new(2, 1, 10, 8, 7)
	for i in 30:
		rb.add(_vec(i, 2), _vec(-i, 1), i % 4)
	check(rb.size() == 18 and rb.ring_size() == 10 and rb.reservoir_size() == 8, "anneau 10 + réservoir 8 après 30 ajouts")
	var ordered := true
	for i in 10:
		ordered = ordered and rb.get_x(i)[0] == 20.0 + i and rb.get_y(i)[0] == -(20.0 + i) and rb.get_tag(i) == (20 + i) % 4
	check(ordered, "l'anneau garde les 10 plus récents, dans l'ordre")
	var old_ok := true
	var seen := {}
	for i in range(10, 18):
		var v := int(rb.get_x(i)[0])
		old_ok = old_ok and v < 20 and not seen.has(v)
		seen[v] = true
	check(old_ok, "le réservoir garde des souvenirs anciens distincts (sortis de l'anneau)")
	check(rb.recent_indices(3) == PackedInt32Array([7, 8, 9]), "indices des plus récents")
	var tagged := rb.indices_with_tag(1)
	var all_tag := true
	for i in tagged:
		all_tag = all_tag and (rb.get_tag(i) & 1) != 0
	check(tagged.size() > 0 and all_tag, "filtrage par étiquette")


## Réservoir : échantillon uniforme de tout le passé sorti de l'anneau.
func _test_replay_uniformity() -> void:
	var rb := ReplayBuffer.new(1, 1, 50, 200, 3)
	for i in 4050:
		rb.add(_vec(i, 1), _vec(0, 1))
	var old_half := 0
	var mean := 0.0
	for i in range(50, 250):
		var v := rb.get_x(i)[0]
		mean += v
		if v < 2000.0:
			old_half += 1
	mean /= 200.0
	check(absf(mean - 2000.0) < 250.0 and old_half > 70 and old_half < 130,
		"réservoir uniforme sur 4000 souvenirs (moyenne %.0f ≈ 2000, %d/200 dans la moitié ancienne)" % [mean, old_half])


func _test_replay_snapshot_and_save() -> void:
	var rb := ReplayBuffer.new(3, 2, 6, 4, 9)
	for i in 13:
		rb.add(_vec(i, 3), _vec(i * 0.5, 2), i)
	var snap := rb.snapshot()
	rb.add(_vec(100, 3), _vec(100, 2), 1)
	check(snap.size() == 10 and snap.get_x(5)[0] == 12.0, "copie indépendante (snapshot)")
	var r := ReplayBuffer.from_dict(JSON.parse_string(JSON.stringify(rb.to_dict())))
	var same := r != null and r.size() == rb.size()
	if same:
		for i in rb.size():
			same = same and r.get_x(i) == rb.get_x(i) and r.get_y(i) == rb.get_y(i) and r.get_tag(i) == rb.get_tag(i)
	check(same, "rechargement JSON : mêmes exemples, même ordre")
	if r:
		r.add(_vec(7, 3), _vec(7, 2))
		rb.add(_vec(7, 3), _vec(7, 2))
		check(r.get_x(r.size() - 1) == rb.get_x(rb.size() - 1) and r.get_x(5) == rb.get_x(5), "même évolution après rechargement (état du générateur conservé)")
