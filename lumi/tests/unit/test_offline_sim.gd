extends LumiTest
## M8 — Vie hors ligne : 8 h simulées → horloge +8 h exactement, besoins bornés et cohérents
## (sommeil la nuit, repas aux sources connues réellement consommées), repousse appliquée,
## épisodes marqués simulés, apprentissage strictement inchangé, déterminisme, plafond 168 h,
## temps négatif → rien. Le monde est chargé par load() (il dépend d'autoloads).

const HOUR := 3600.0
const DAY := 86400.0

var world = null
var bushes: Array[String] = []


func run() -> void:
	world = load("res://src/world/world.gd").new()
	root.add_child(world)
	world.build({"sounds": false, "ambient_life": 0.3})
	for k in world.entities:
		if world.entities[k].kind == "bush_blue":
			bushes.append(str(k))
	bushes.sort()
	check(bushes.size() >= 2, "le monde a des buissons à baies bleues (%d)" % bushes.size())
	var now := float(root.get_node("SimClock").world_time)
	var base: float = floor(now / DAY) * DAY + DAY   # demain, minuit (heure locale du monde)
	_test_known_foods()
	_test_day(base + 14.0 * HOUR)
	_test_night(base + 22.0 * HOUR)
	_test_determinism(base + 9.0 * HOUR)
	_test_cap(base + 12.0 * HOUR)
	_test_negative(base + 12.0 * HOUR)


## État d'esprit plausible : besoins, émotions, personnalité, connaissances et modèles appris.
func _mind_state(satiety: float, food_concept := true) -> Dictionary:
	var nd := Needs.new()
	nd.satiety = satiety
	nd.energy = 0.7
	var insts := []
	for k in bushes.slice(0, 2):
		insts.append({"key": k, "concept_id": 3, "seen_count": 4})
	insts.append({"key": "stone_1", "concept_id": 5, "seen_count": 2})
	var sum := [0.0, 0.1, 0.0, 0.3, 1.2, 0.26 if food_concept else 0.0, 0.6, 2.0, 0.0, 2.0]
	return {"format": "lumi.mind", "version": 1, "needs": nd.to_dict(), "emotions": Emotions.new().to_dict(),
		"personality": Personality.new().to_dict(),
		"semantic": {"format": "lumi.semantic", "version": 1, "data": {"3": {"eat": {"n": 2, "ok": 2, "sum": sum,
			"events": {}, "fails": {}}}}, "heights": {}},
		"beliefs": {"format": "lumi.beliefs", "version": 1, "instances": insts, "places": [],
			"map": {"format": "lumi.cogmap", "cells": [1, 2, 3, 4]}, "concepts": {"format": "lumi.concepts", "protos": [[0.1, 0.2]]}},
		"effects": {"format": "lumi.effect_model", "members": [[0.11, -0.4, 0.93]], "samples": 42},
		"jump": {"format": "lumi.jump_skill", "theta": [0.5, 0.25], "trials": 9},
		"decision": {"format": "lumi.decision", "q": {"format": "lumi.q_learner", "w": [0.3, -0.2]}},
		"progress": {"format": "lumi.progress", "regions": {"eat|3": [0.2, 0.1]}}}


func _sim(seed: int):
	var sim := OfflineSim.new()
	sim.world = world
	sim.seed = seed
	return sim


func _states() -> String:
	var d := {}
	for k in world.entities:
		var e = world.entities[k]
		if not bool(e.prop("alive", false)):
			d[k] = [e.present, e.state]
	return JSON.stringify(d)


func _berries(keys: Array) -> int:
	var n := 0
	for k in keys:
		n += int(world.entity_by_key(k).state.get("berries", 0))
	return n


func _needs_ok(r: Dictionary, what: String) -> void:
	var ok := true
	for n in Needs.NAMES:
		var v := float(r["needs"].get(n, -1.0))
		ok = ok and v >= 0.0 and v <= 1.0
	check(ok, "%s : besoins dans [0, 1] %s" % [what, str(r["needs"])])


func _learning_unchanged(before: Dictionary, after: Dictionary, what: String) -> void:
	var same := true
	for k in before:
		if k in ["needs", "emotions"]:
			continue
		same = same and JSON.stringify(before[k]) == JSON.stringify(after.get(k))
	check(same and before.size() == after.size(), "%s : état d'apprentissage strictement inchangé" % what)


func _test_known_foods() -> void:
	var ms := _mind_state(0.5)
	var foods := OfflineSim.known_foods(ms)
	check(foods == bushes.slice(0, 2), "sources connues = instances du concept nourrissant (%s)" % str(foods))
	var exp := [{"verb": "eat", "instance_key": "apple_c9", "effects": PackedFloat32Array([0, 0, 0, 0, 0.5, 0.35, 0, 1, 0, 1])},
		{"verb": "eat", "instance_key": "bush_red_1", "effects": [0, 0, 0, 0, -0.55, 0.08, 0, 1, 0, 1]}]
	var f2 := OfflineSim.known_foods(_mind_state(0.5, false), exp)
	check(f2 == ["apple_c9"], "expériences : seul ce qui a nourri et plu compte (%s)" % str(f2))


func _test_day(t0: float) -> void:
	var ms := _mind_state(0.5)
	var foods := OfflineSim.known_foods(ms)
	var b0 := _berries(foods)
	var r: Dictionary = _sim(77).run(t0, 8.0 * HOUR, ms, foods)
	check(r["t1"] - r["t0"] == 8.0 * HOUR and r["elapsed"] == 8.0 * HOUR, "8 h simulées : horloge +8 h exactement")
	check(int(r["steps"]) == 48, "pas de 10 min (%d pas)" % int(r["steps"]))
	_needs_ok(r, "jour")
	check(not r["meals"].is_empty() and int(r["bites"]) > 0, "Lumi a faim et mange à une source connue (%d bouchées)" % int(r["bites"]))
	var b1 := _berries(foods)
	check(b1 == b0 - int(r["bites"]) + int(r["regrowth"]["berries"]), "baies réellement consommées dans le monde (%d → %d)" % [b0, b1])
	check(float(r["needs"]["satiety"]) > 0.3, "satiété entretenue par les repas (%.2f)" % float(r["needs"]["satiety"]))
	check(bool(r["asleep_at_end"]) and float(r["slept_s"]) > 0.0, "endormi à 22 h (nuit)")
	var all_sim := true
	for e in r["episodes"] + r["journal"]:
		all_sim = all_sim and bool(e.get("simulated", false))
	check(all_sim and r["episodes"].size() >= 2, "épisodes et journal marqués simulés (%d épisodes)" % r["episodes"].size())
	check(str(r["summary"]).contains("résumé simulé") and str(r["summary"]).contains("mangé"), "résumé véridique : " + str(r["summary"]))
	_learning_unchanged(ms, r["mind_state"], "jour")
	check(JSON.stringify(r["mind_state"]["needs"]) != JSON.stringify(ms["needs"]), "besoins mis à jour dans l'état de l'esprit")


func _test_night(t0: float) -> void:
	var ms := _mind_state(0.9)
	ms["semantic"]["data"].clear()   # aucune nourriture connue
	var spare: String = bushes[bushes.size() - 1]
	var e = world.entity_by_key(spare)
	e.state["berries"] = 0
	e.state["berries_t"] = t0
	e.state["berries_p"] = 0.0
	var social0 := float(ms["needs"]["social"])
	var r: Dictionary = _sim(5).run(t0, 8.0 * HOUR, ms, OfflineSim.known_foods(ms))
	_needs_ok(r, "nuit")
	check(float(r["slept_s"]) >= 6.5 * HOUR, "sommeil la nuit (%.1f h)" % (float(r["slept_s"]) / HOUR))
	check(float(r["needs"]["energy"]) > 0.9, "énergie refaite au réveil (%.2f)" % float(r["needs"]["energy"]))
	check(r["meals"].is_empty(), "pas de repas sans nourriture connue")
	check(int(e.state["berries"]) == 2 and int(r["regrowth"]["berries"]) >= 2, "repousse appliquée : 0 → %d baies en 8 h" % int(e.state["berries"]))
	check(float(r["needs"]["social"]) < social0 and float(r["missing_owner"]) > 1.0 - social0, "le manque du propriétaire augmente")
	var has_sleep := false
	for ep in r["episodes"]:
		has_sleep = has_sleep or (ep["kind"] == "sommeil" and ep["place"] == "nid")
	check(has_sleep, "épisode de sommeil au nid")
	_learning_unchanged(ms, r["mind_state"], "nuit")


func _test_determinism(t0: float) -> void:
	var snap: Dictionary = world.to_save()
	var ms := _mind_state(0.4)
	var foods := OfflineSim.known_foods(ms)
	var r1: Dictionary = _sim(1234).run(t0, 30.0 * HOUR, ms, foods)
	var w1 := _states()
	world.from_save(snap)
	var r2: Dictionary = _sim(1234).run(t0, 30.0 * HOUR, ms, foods)
	var w2 := _states()
	check(JSON.stringify(r1) == JSON.stringify(r2), "deux exécutions identiques : même résultat")
	check(w1 == w2, "deux exécutions identiques : même monde")
	check(int(r1["bites"]) > 0 and float(r1["slept_s"]) > 0.0, "30 h : repas et sommeil")
	world.from_save(snap)


func _test_cap(t0: float) -> void:
	var r: Dictionary = _sim(9).run(t0, 200.0 * HOUR, _mind_state(0.6), [])
	check(r["elapsed"] == 168.0 * HOUR and r["t1"] - r["t0"] == 168.0 * HOUR and bool(r["capped"]), "plafond de 168 h")
	_needs_ok(r, "168 h")
	check(float(r["needs"]["satiety"]) == 0.0, "sans nourriture connue, la faim reste vraie (satiété 0)")
	check(str(r["summary"]).contains("faim"), "le résumé le dit : " + str(r["summary"]))


func _test_negative(t0: float) -> void:
	var before := _states()
	var ms := _mind_state(0.5)
	for el in [-3600.0, 0.0, NAN]:
		var r: Dictionary = _sim(3).run(t0, el, ms, OfflineSim.known_foods(ms))
		check(r["t1"] == t0 and int(r["steps"]) == 0 and r["episodes"].is_empty() and r["mind_state"] == ms,
			"temps %s → rien n'est simulé" % str(el))
	check(_states() == before, "temps négatif : monde inchangé")
