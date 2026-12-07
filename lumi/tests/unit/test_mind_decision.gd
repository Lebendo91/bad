extends LumiTest
## Décision : choix softmax influencé par les émotions (M9), engagement, pile d'intentions,
## caractéristiques φ, machine à étapes d'une option (avec un faux esprit).


## Faux corps : enregistre les ordres reçus.
class FakeBody extends RefCounted:
	var log: Array = []
	func follow_path(_p, _pace := "walk") -> void: log.append("path")
	func stop() -> void: log.append("stop")
	func look_at_point(_p, _d := 1.5) -> void: pass
	func face_toward(_p) -> void: pass
	func play_gesture(g: String) -> void: log.append(g)
	func sit_down() -> void: log.append("sit")
	func lie_down() -> void: log.append("lie")
	func stand_up() -> void: log.append("stand")


## Faux esprit : le strict nécessaire de l'interface utilisée par Option.
class FakeMind extends RefCounted:
	var t := 0.0
	var creature := FakeBody.new()
	var beliefs := Beliefs.new()
	var needs := Needs.new()
	var rng := RandomNumberGenerator.new()
	var pos := Vector3.ZERO
	var navs := 0
	var actions: Array = []
	func now() -> float: return t
	func self_pos() -> Vector3: return pos
	func is_busy() -> bool: return false
	func owner_point() -> Vector3: return Vector3(0, 0, 5)
	func nearest_water(_p) -> Vector3: return Vector3.INF
	func wake_requested() -> bool: return false
	func target_radius(_k: String) -> float: return 0.0
	func start_direct(_o, _g: Vector3, _s: float) -> void: pass
	func begin_sleep() -> void: pass
	func end_sleep() -> void: pass
	func start_nav(o, goal: Vector3, _stop: float, _pace: String) -> String:
		navs += 1
		o.current_step()["_eta"] = 20.0
		pos = goal   # le corps y arrivera
		return ""
	func start_action(_o, st: Dictionary) -> String:
		actions.append(st["verb"])
		return ""
	func start_jump(_o, _k: String) -> String:
		return ""


func run() -> void:
	_emotions_change_choices()
	_engagement_and_features()
	_intention_stack()
	_option_machine()
	_learned_taste()


func _candidates() -> Array:
	var out := []
	out.append(Option.rest(Vector3.INF, "", 20.0))
	var sl := Option.sleep(Vector3.INF)
	out.append(sl)
	var ex := Option.explore(Vector3(10, 0, 0))
	ex.feat = {"dist": 10.0, "gain": 0.8}
	out.append(ex)
	var it := Option.interact("k1", "throw", "ce galet")
	it.feat = {"dist": 3.0, "novelty": 0.6, "interest": 0.5, "disagreement": 0.02}
	out.append(it)
	var iv := Option.investigate("k2", "cette chose")
	iv.feat = {"dist": 4.0, "novelty": 0.9}
	out.append(iv)
	out.append(Option.social(false))
	out.append(Option.idle("stretch"))
	return out


func _state(tired: bool) -> Dictionary:
	var n := Needs.new()
	var e := Emotions.new()
	if tired:
		n.energy = 0.15
		e.level["fatigue"] = 0.85
		e.level["curiosity"] = 0.1
		e.level["calm"] = 0.5
	else:
		n.energy = 0.9
		e.level["fatigue"] = 0.05
		e.level["curiosity"] = 0.8
		e.level["joy"] = 0.7
		e.level["excitement"] = 0.5
	return {"needs": n, "emo": e, "traits": Personality.new().traits, "hour": 15.0, "night": 0.0}


func _share(counts: Dictionary, types: Array, total: int) -> float:
	var s := 0
	for t in types:
		s += int(counts.get(t, 0))
	return float(s) / float(total)


func _emotions_change_choices() -> void:
	var results := {}
	for tired in [true, false]:
		var d := Decision.new(5)
		var s := _state(tired)
		var counts := {}
		for i in 400:
			var o := d.choose(_candidates(), s)
			counts[o.type] = int(counts.get(o.type, 0)) + 1
		results[tired] = counts
	var rest_tired := _share(results[true], ["rest", "sleep"], 400)
	var rest_fresh := _share(results[false], ["rest", "sleep"], 400)
	var cur_tired := _share(results[true], ["explore", "interact", "investigate"], 400)
	var cur_fresh := _share(results[false], ["explore", "interact", "investigate"], 400)
	print("  fatigué : repos %.2f, curiosité %.2f | dispos et curieux : repos %.2f, curiosité %.2f" % [rest_tired, cur_tired, rest_fresh, cur_fresh])
	check(rest_tired > 0.5 and rest_tired > 3.0 * rest_fresh, "M9 : la fatigue fait choisir repos/sommeil")
	check(cur_fresh > 0.5 and cur_fresh > 2.0 * cur_tired, "M9 : curiosité et joie font explorer et expérimenter")
	var d2 := Decision.new(5)
	var o := d2.choose(_candidates(), _state(false))
	check(o.reason != "" and d2.last.has("p"), "raison du choix en français : « %s »" % o.reason)
	var top: Array = d2.last.get("top", [])
	check(top.size() == mini(3, _candidates().size()) and float(top[0]["p"]) >= float(top[-1]["p"]) and str(top[0]["label"]) != "",
		"les 3 meilleures options et leurs probabilités sont exposées (%s)" % [top])


func _engagement_and_features() -> void:
	var d := Decision.new(3)
	var s := _state(false)
	var cands := _candidates()
	var it: Option = cands[3]
	d.utility(it, s)
	var u0 := it.utility
	s["current_sig"] = it.signature()
	d.utility(it, s)
	check(it.utility > u0 + 0.2, "bonus d'engagement pour l'option en cours")
	var phi := d.features(it, s)
	check(phi.size() == Decision.FEATURE_DIM and phi[21] > 0.0 and phi[23] > 0.0, "φ(s, o) : 24 caractéristiques")
	# Apprentissage par renforcement : une récompense répétée augmente la valeur de l'option.
	var before := d.q.value(phi, "interact")
	for i in 20:
		d.q.update(phi, "interact", 1.0, 1.0, phi, Option.TYPES, true)
	check(d.q.value(phi, "interact") > before + 0.5, "QLearner : la valeur apprise influence l'utilité")


func _intention_stack() -> void:
	var d := Decision.new()
	var o := Option.interact("k1", "push", "ce caillou")
	o.reason = "je voulais voir si ça bouge"
	check(d.push_intention(o, 100.0, 60.0), "intention empilée")
	check(d.top_intention(120.0).get("sig", "") == o.signature(), "reprise : sommet de pile valide")
	check(d.top_intention(200.0).is_empty(), "l'intention expire")
	for i in 6:
		d.push_intention(Option.investigate("k%d" % i, "x"), 300.0)
	check(d.stack.size() == Decision.STACK_MAX, "pile bornée")
	check(not d.push_intention(Option.social(true), 300.0), "une option non reprenable n'est pas empilée")
	var d2 := Decision.new()
	check(d2.from_dict(d.to_dict()) and d2.stack.size() == d.stack.size(), "pile d'intentions persistée")
	d2.remove_intention(str(d2.stack[0]["sig"]))
	check(d2.stack.size() == Decision.STACK_MAX - 1, "intention retirée")


func _option_machine() -> void:
	var m := FakeMind.new()
	m.beliefs.time_source = func() -> float: return m.t
	var f := PackedFloat32Array()
	f.resize(14)
	m.beliefs.observe("k1", Vector3(3, 0, 0), 0.05, f, 0.02, 0.9, true)
	var o := Option.interact("k1", "push", "ce caillou")
	o.t_start = 0.0
	o.update(m, 0.1)
	check(m.navs == 1 and o.current_step()["do"] == "nav", "étape 1 : naviguer vers l'objet")
	o.on_arrived(true, "")
	o.update(m, 0.1)
	check(m.actions == ["push"] and o.current_step()["do"] == "act", "étape 2 : agir")
	o.on_action_done({"fail": "trop loin", "v": PackedFloat32Array(), "events": []})
	o.update(m, 0.1)
	check(o.current_step()["do"] == "nav" and m.navs == 2, "moyens-fins : « trop loin » → se rapprocher")
	o.on_arrived(true, "")
	o.update(m, 0.1)
	check(m.actions.size() == 2, "le geste est réessayé")
	o.on_action_done({"fail": "", "v": PackedFloat32Array(), "events": ["moved"]})
	o.update(m, 0.1)
	check(o.current_step()["do"] == "observe", "étape 3 : observer le résultat")
	m.t = 2.0
	o.update(m, 0.1)
	check(o.status == Option.DONE, "option terminée")
	var o2 := Option.eat("k1", "ce caillou")
	o2.t_start = 2.0
	o2.update(m, 0.1)
	o2.on_arrived(true, "")
	o2.update(m, 0.1)
	o2.on_action_done({"fail": "pas comestible", "v": PackedFloat32Array(), "events": ["yuck"]})
	o2.update(m, 0.1)
	check(o2.status == Option.FAILED and o2.fail_reason == "pas comestible", "échec propre avec raison")
	var o3 := Option.explore(Vector3(30, 0, 0))
	o3.t_start = 2.0
	m.pos = Vector3.ZERO
	o3.update(m, 0.1)
	m.t = 2.0 + o3.max_duration + 1.0
	o3.update(m, 0.1)
	check(o3.status == Option.FAILED and o3.fail_reason == "trop long" and "stop" in m.creature.log, "expiration : arrêt du trajet")
	m.beliefs.time_source = Callable()


## M4 : un goût désagréable appris (connaissances sémantiques) réduit le choix « manger ».
func _learned_taste() -> void:
	var sem := Semantic.new()
	var good := PackedFloat32Array()
	good.resize(10)
	good[Semantic.NUTRITION] = 0.5
	var bad := good.duplicate()
	good[Semantic.TASTE] = 0.6
	bad[Semantic.TASTE] = -0.8
	for i in 3:
		sem.record(1, "eat", good, ["ate"], "")
		sem.record(2, "eat", bad, ["ate", "yuck"], "")
	var s := _state(false)
	(s["needs"] as Needs).satiety = 0.4
	var d := Decision.new(9)
	var counts := {1: 0, 2: 0}
	for i in 300:
		var cands := []
		for cid in [1, 2]:
			var o := Option.eat("k%d" % cid, "x")
			o.concept_id = cid
			o.feat = {"dist": 3.0, "pred_nutrition": sem.mean_fx(cid, "eat", Semantic.NUTRITION),
				"pred_taste": sem.mean_fx(cid, "eat", Semantic.TASTE)}
			cands.append(o)
		counts[d.choose(cands, s).concept_id] += 1
	print("  manger : bon goût appris %d / mauvais goût appris %d" % [counts[1], counts[2]])
	check(counts[1] > 3 * counts[2], "M4 : le mauvais goût appris réduit le choix de manger ce concept")
	check("x ont mauvais goût" in sem.facts(2, "x"), "le mauvais goût devient un fait sémantique")
