extends LumiTest
## Besoins, émotions (habituation, demi-vies, humeur), personnalité, récompenses (habituation,
## plafonds, refus de l'erreur brute), propriétaire, connaissances sémantiques.


func run() -> void:
	_needs()
	_emotions()
	_personality()
	_rewards()
	_social()
	_semantic()


func _needs() -> void:
	var n := Needs.new()
	n.energy = 0.8
	n.tick(3600.0, {"pose": "walk"})
	check_near(n.energy, 0.8 + Needs.ENERGY_WALK, 1e-4, "énergie : −0,25/h en marche")
	n.tick(3600.0, {"pose": "sleep"})
	check_near(n.energy, 0.8 + Needs.ENERGY_WALK + Needs.ENERGY_SLEEP, 1e-4, "énergie : +0,35/h endormi")
	var s0 := n.satiety
	n.tick(1800.0, {"pose": "stand"})
	check_near(n.satiety, s0 + 0.5 * Needs.SATIETY_RATE, 1e-4, "satiété : −0,08/h")
	var c0 := n.comfort
	n.tick(600.0, {"pose": "stand", "wet": 1.0})
	check(n.comfort < c0, "mouillé : le confort baisse")
	check(n.eat(1.0) > 0.0 and n.satiety <= 1.0, "manger remonte la satiété (bornée)")
	var m := Needs.new()
	check(m.from_dict(n.to_dict()) and is_equal_approx(m.energy, n.energy), "besoins : sérialisation")


func _emotions() -> void:
	var e := Emotions.new()
	var effs := []
	for i in 5:
		e.level["surprise"] = 0.0
		effs.append(e.impulse("surprise", 0.5, "le même bruit", 10.0 + i))
	check(effs[4] < effs[0] * 0.4, "habituation : 5e impulsion de même cause bien plus faible (%.3f → %.3f)" % [effs[0], effs[4]])
	e.level["surprise"] = 0.0
	check_near(e.impulse("surprise", 0.5, "une cause nouvelle", 15.0), 0.5, 1e-4, "une cause nouvelle n'est pas habituée")
	check(e.habituation("surprise", "le même bruit", 15.0 + 3600.0) > 0.95, "l'habituation s'efface avec le temps")
	var n := Needs.new()
	e.update_baselines({"curiosity": 0.7}, n, 0.0)
	e.level["joy"] = 0.9
	var b := float(e.baseline["joy"])
	e.tick(Emotions.HALF_LIFE["joy"])
	check_near(float(e.level["joy"]), b + (0.9 - b) * 0.5, 0.02, "retour à la ligne de base en une demi-vie")
	e.level["sadness"] = 0.0
	e.level["joy"] = 0.8
	e.tick(0.0)
	var v_happy := e.valence
	e.level["joy"] = 0.0
	e.level["sadness"] = 0.8
	e.tick(0.0)
	check(v_happy > 0.3 and e.valence < -0.3, "humeur : valence suit joie et tristesse (%.2f / %.2f)" % [v_happy, e.valence])
	var md := e.mood()
	check(md.has("valence") and md.has("arousal") and md.has("fatigue") and md.size() == 11, "mood() : contrat creature.mood")
	var calm := Emotions.new()
	calm.level["curiosity"] = 0.0
	calm.level["fatigue"] = 0.9
	var lively := Emotions.new()
	lively.level["curiosity"] = 0.9
	lively.level["excitement"] = 0.8
	check(lively.temperature() > 2.0 * calm.temperature(), "température : curiosité/excitation ↑, fatigue ↓")
	e.impulse("joy", 0.4, "un compliment", 20.0)
	check(e.last_cause("joy") == "un compliment", "causes récentes gardées")
	var e2 := Emotions.new()
	check(e2.from_dict(e.to_dict()) and is_equal_approx(e2.get_level("joy"), e.get_level("joy")), "émotions : sérialisation")


func _personality() -> void:
	var p := Personality.new()
	var s0 := p.get_trait("sociability")
	for i in 10:
		p.on_event("praise", float(i))
	check_near(p.get_trait("sociability"), s0 + 10.0 * Personality.STEP, 1e-5, "compliments → sociabilité ↑ (0,002/événement)")
	var c0 := p.get_trait("caution")
	p.on_event("fell_in_water", 1.0)
	check(p.get_trait("caution") > c0, "chute dans l'eau → prudence ↑")
	for i in 1000:
		p.on_event("praise", 2.0)
	check(p.get_trait("sociability") <= Personality.HI, "traits bornés")


func _rewards() -> void:
	var r := Rewards.new()
	var first := float(r.compute({"learning": 1.0}, "throw|3", 0.0)["total"])
	var later := 0.0
	for i in 6:
		later = float(r.compute({"learning": 1.0}, "throw|3", 1.0 + i)["total"])
	check(later < first * 0.35, "habituation : répéter la même expérience rapporte de moins en moins (%.3f → %.3f)" % [first, later])
	var r2 := Rewards.new()
	var sum := 0.0
	for i in 40:
		sum += float(r2.compute({"discovery": 1.0}, "clé%d" % i, float(i))["parts"].get("discovery", 0.0))
	check(sum <= Rewards.CAPS["discovery"] + 1e-4, "plafond par fenêtre : %.2f ≤ %.2f" % [sum, Rewards.CAPS["discovery"]])
	var r3 := Rewards.new()
	var res := r3.compute({"error": 5.0, "surprise": 3.0, "success": 1.0}, "x", 0.0)
	check(not res["parts"].has("error") and not res["parts"].has("surprise") and r3.refused == 2, "l'erreur brute n'est jamais récompensée")
	var p1 := float(r3.compute({"failure": 1.0}, "y", 1.0)["total"])
	var p2 := float(r3.compute({"failure": 1.0}, "y", 2.0)["total"])
	check(p1 < 0.0 and is_equal_approx(p1, p2), "les pénalités ne s'habituent pas")
	check(float(r3.compute({"needs": 100.0}, "z", 3.0)["total"]) <= Rewards.TOTAL_MAX, "total borné")


func _social() -> void:
	var s := Social.new()
	var out := s.on_message("Tu es génial !", {"intent": "praise", "intents": ["praise"], "sentiment": 0.8}, 100.0)
	check(float(out["joy"]) > 0.3 and s.praises == 1, "compliment → joie")
	out = s.on_message("viens ici", {"intent": "come_here", "intents": ["come_here"], "sentiment": 0.1}, 110.0)
	check(out["request"] == "come_here" and s.pending_request(111.0)["type"] == "come_here", "requête « viens »")
	check(s.pending_request(110.0 + 3600.0).is_empty(), "les requêtes expirent")
	s.on_message("je m'appelle Zoé", {"intent": "owner_name", "name": "Zoé"}, 120.0)
	var s2 := Social.new()
	check(s2.from_dict(s.to_dict()) and s2.owner_name == "Zoé", "nom du propriétaire mémorisé et sérialisé")


func _semantic() -> void:
	var sem := Semantic.new()
	var v := PackedFloat32Array()
	v.resize(10)
	for i in 3:
		sem.record(4, "throw", v, ["splash", "sank"], "")
	var facts := sem.facts(4, Semantic.label_for("galet", PackedFloat32Array()))
	check("les galets coulent" in facts, "fait appris : « les galets coulent » (%s)" % [facts])
	var w := v.duplicate()
	w[5] = 0.6
	w[4] = 0.5
	for i in 2:
		sem.record(7, "eat", w, ["ate"], "")
	check(7 in sem.foods() and "les pommes ont bon goût" in sem.facts(7, "les pommes"), "nourriture apprise")
	sem.record(9, "fill", v, ["filled"], "")
	check(sem.containers() == [9], "récipient appris par un « remplir » réussi")
	var f := PackedFloat32Array([0.9, 0.1, 0.1, 0.9, 0.1, 0.1, 0.2, 0.9, 0, 0, 0, 0, 0, 0])
	check(Semantic.describe(f) == "les petites choses rouges et rondes", "description d'apparence : %s" % Semantic.describe(f))
	check(Semantic.label_one("pomme", f, "f") == "cette pomme", "singulier avec genre appris")
	var s2 := Semantic.new()
	check(s2.from_dict(sem.to_dict()) and s2.count(4, "throw") == 3 and s2.containers() == [9], "sémantique : sérialisation")
