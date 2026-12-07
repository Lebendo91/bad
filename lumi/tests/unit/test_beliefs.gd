extends LumiTest
## Croyances : instances, nouveauté décroissante, déplacement, changement d'apparence,
## file d'événements bornée, requêtes, lieux, focus, concepts, sérialisation.

var _t := [5000.0]


func _f(v: float) -> PackedFloat32Array:
	var f := PackedFloat32Array()
	f.resize(14)
	f.fill(v)
	return f


func run() -> void:
	var b := Beliefs.new()
	b.time_source = func() -> float: return _t[0]
	b.map.time_source = b.time_source
	var f := _f(0.5)
	var r := b.observe("a", Vector3(1, 0, 1), 0.05, f, 0.02, 0.9, true, 2.0)
	check(r["new"] and b.instance("a")["novelty"] == 1.0 and b.instance("a")["visible"], "nouvelle instance, nouveauté 1")
	# Nouveauté décroissante avec les observations nettes, pas avec les floues.
	var prev := 1.0
	var mono := true
	for i in 40:
		_t[0] += 0.2
		b.observe("a", Vector3(1, 0, 1), 0.05, f, 0.02, 0.9, true, 2.0)
		var n := float(b.instance("a")["novelty"])
		mono = mono and n < prev
		prev = n
	check(mono and prev < 0.6, "nouveauté strictement décroissante (%.2f après 40 observations)" % prev)
	b.observe("a", Vector3(1, 0, 1), 0.05, f, 0.02, 0.3, false, 2.0)
	check(float(b.instance("a")["novelty"]) == prev and int(b.instance("a")["seen_count"]) == 42, "observation floue : nouveauté inchangée, comptée")
	# Bruit de position : fusion ; vrai déplacement : « moved ».
	r = b.observe("a", Vector3(1.1, 0, 0.95), 0.05, f, 0.02, 0.9, true, 2.0)
	check(float(r["moved"]) == 0.0 and (b.instance("a")["pos"] as Vector3).distance_to(Vector3(1, 0, 1)) < 0.1, "petit écart = bruit fusionné")
	r = b.observe("a", Vector3(3, 0, 1), 0.05, f, 0.02, 0.9, true, 2.0)
	check(float(r["moved"]) > 1.5 and (b.instance("a")["pos"] as Vector3).x == 3.0, "déplacement de 2 m détecté")
	# Changement d'apparence confirmé sur deux observations nettes.
	var g := f.duplicate()
	g[13] = 1.0
	var c1 := b.observe("a", Vector3(3, 0, 1), 0.05, g, 0.02, 0.9, true, 2.0)
	var c2 := b.observe("a", Vector3(3, 0, 1), 0.05, g, 0.02, 0.9, true, 2.0)
	check(not c1["changed"] and c2["changed"] and b.instance("a")["features"][13] == 1.0, "changement d'apparence confirmé à la 2e observation")
	# Visibilité, requêtes.
	b.observe("b", Vector3(-4, 0, 0), 0.05, _f(0.2), 0.02, 0.8, true, 4.0)
	b.end_observations({"a": true})
	check(b.visible_instances().size() == 1 and b.visible_instances()[0]["key"] == "a" and not b.instance("b")["visible"], "visibles : seulement ce qui a été perçu")
	_t[0] += 100.0
	b.observe("a", Vector3(3, 0, 1), 0.05, g, 0.02, 0.9, true, 2.0)
	check(b.known_instances(10.0).size() == 1 and b.known_instances().size() == 2, "known_instances filtre par âge")
	var near := b.nearest_known(Vector3(-3, 0, 0), Callable())
	var near_f := b.nearest_known(Vector3(-3, 0, 0), func(i: Dictionary) -> bool: return i["key"] != "b")
	check(near["key"] == "b" and near_f["key"] == "a", "nearest_known avec et sans filtre")
	b.mark_gone("b")
	check(b.instance("b")["gone"] and b.known_instances().size() == 1 and b.nearest_known(Vector3(-3, 0, 0), Callable())["key"] == "a", "objet disparu : exclu des connus")
	# Concepts (vrai ConceptLearner).
	var oa := b.concepts.observe(b.instance("a")["features"])
	b.set_concept("a", oa["concept_id"], 0.9, oa["created"])
	b.set_concept("b", oa["concept_id"], 0.9, false)
	check(b.instances_of_concept(oa["concept_id"]).size() == 2 and b.instances_of_concept(999).is_empty(), "instances_of_concept")
	# Événements : fenêtre et borne.
	var id0 := b.last_event_id()
	b.add_event("sound", "", Vector3(1, 2, 3), 0.4, {"dir": Vector3(1, 0, 0), "timbre": "clac"})
	_t[0] += 30.0
	b.add_event("new_thing", "a", Vector3.ZERO, 1.7, {})
	check(b.recent_events(10.0).size() == 1 and b.recent_events(60.0).size() == 2 and b.events_after(id0).size() == 2, "recent_events / events_after")
	check(b.events.back()["salience"] == 1.0, "saillance bornée à 1")
	for i in 500:
		b.add_event("moved", "a", Vector3.ZERO, 0.5)
	check(b.events.size() == Beliefs.MAX_EVENTS and b.events.back()["id"] == b.last_event_id(), "file bornée à %d" % Beliefs.MAX_EVENTS)
	# Lieux : fusion d'un lieu du même type tout proche, filtre par type.
	var p1 := b.add_place("mon nid", "sleep", Vector3(0, 0, 7))
	var p2 := b.add_place("", "sleep", Vector3(1, 0, 8))
	var p3 := b.add_place("l'étang", "water", Vector3(29, 0, 29))
	check(p1["id"] == p2["id"] and int(p1["visits"]) == 2 and p1["name"] == "mon nid" and p3["id"] != p1["id"], "lieux : fusion et création")
	check(b.nearest_place(Vector3(20, 0, 20))["id"] == p3["id"] and b.nearest_place(Vector3(20, 0, 20), "sleep")["id"] == p1["id"], "nearest_place (type)")
	b.set_focus("a")
	check(b.focus_key == "a" and b.focus_time == _t[0], "focus d'attention")
	b.instance("a")["notes"]["goût"] = 0.5
	b.note_interaction("a")
	check(b.instance("a")["last_interaction"] == _t[0], "interaction notée")
	b.map.observe_cell(3.5, 1.5, 0, 0.3, 0.0)
	b.map.visit(Vector3(3.5, 0, 1.5))
	# Sérialisation : aller-retour identique, types restaurés.
	var d1 := b.to_dict()
	var b2 := Beliefs.new()
	b2.from_dict(d1)
	var j1 := JSON.stringify(d1, "", true, true)
	check(JSON.stringify(b2.to_dict(), "", true, true) == j1, "aller-retour identique (%d octets)" % j1.length())
	var ia: Dictionary = b2.instance("a")
	check(ia["pos"] is Vector3 and ia["features"] is PackedFloat32Array and ia["features"] == b.instance("a")["features"] \
			and b2.places[0]["pos"] is Vector3 and b2.events.size() == b.events.size(), "types restaurés (Vector3, PackedFloat32Array)")
	check(b2.map.known_fraction() == b.map.known_fraction() and b2.concepts.size() == b.concepts.size() \
			and b2.concepts.recognize(ia["features"])["concept_id"] == oa["concept_id"], "carte et concepts restaurés")
	var b3 := Beliefs.new()
	b3.from_dict(JSON.parse_string(j1))
	var d3 := b3.to_dict()
	var d1c := d1.duplicate()
	d1c.erase("concepts")
	d3.erase("concepts")
	check(JSON.stringify(d3, "", true, true) == JSON.stringify(d1c, "", true, true), "aller-retour identique via JSON (hors concepts)")
	check(b3.instance("b")["gone"] and b3.places.size() == 2 and b3.focus_key == "a", "état restauré via JSON")
