extends LumiTest
## Corps de Lumi dans un faux monde (vrai terrain, vraies règles) : marche, arrêt devant l'eau
## profonde, saut (formules et prédiction), saut sur une souche, prise d'objet, gestes.
## Les classes sont chargées par load() (elles dépendent d'autoloads).

var W = null
var C = null
var CS = null


func run() -> void:
	CS = load("res://src/creature/creature.gd")
	W = load("res://tests/lib/stub_world.gd").new()
	root.add_child(W)
	W.build()
	C = CS.new()
	W.add_child(C)
	C.setup(W)
	await _test_walk()
	await _test_deep_water()
	await _test_jump_apex()
	await _test_jump_stump()
	await _test_hold()
	await _test_perform()


func _place(x: float, z: float, heading := 0.0) -> void:
	C.teleport(Vector3(x, W.terrain.height_at(x, z) + 0.03, z), heading)
	await physics_frames(20)


## Attend un signal (temps simulé) ; renvoie ses arguments ou [] si délai dépassé.
func _wait_signal(sig_name: String, timeout: float, on_frame := Callable()) -> Array:
	var box := []
	var cb := func(a = null, b = null) -> void:
		if box.is_empty():
			box.append([a, b])
	C.connect(sig_name, cb)
	var t := 0.0
	while box.is_empty() and t < timeout:
		await physics_frame
		t += 1.0 / 60.0
		if on_frame.is_valid():
			on_frame.call()
	C.disconnect(sig_name, cb)
	if box.is_empty():
		return []
	return [box[0][0], box[0][1], t]


func _test_walk() -> void:
	await _place(-3.0, -12.0, 0.0)
	var start: Vector3 = C.global_position
	var steps_before: int = W.count("footstep")
	var goal := Vector3(-3.0, 0.0, -17.0)
	C.go_to(goal, "walk", 0.2)
	var tgt := [0.0]
	var r := await _wait_signal("arrived", 10.0, func() -> void: tgt[0] = maxf(tgt[0], float(C.get_proprio()["target_speed"])))
	check(float(tgt[0]) > 0.9 and float(tgt[0]) < 1.4, "proprioception : vitesse voulue en marche (%.2f m/s)" % float(tgt[0]))
	check(not r.is_empty() and r[0] == true, "marche de 5 m : arrivée signalée (ok)")
	if not r.is_empty():
		check(float(r[2]) < 6.0, "marche de 5 m en %.2f s (< 6 s)" % float(r[2]))
	var d := MathX.flat_dist(C.global_position, goal)
	check(d < 0.35, "arrivé près du but (%.2f m)" % d)
	check(MathX.flat_dist(C.global_position, start) > 4.6, "déplacement réel ≥ 4,6 m")
	check(W.count("footstep") > steps_before + 6, "pas sonores émis (%d)" % (W.count("footstep") - steps_before))
	await physics_frames(15)
	check(C.get_proprio()["pose"] == "stand", "pose « stand » à l'arrêt")
	check(float(C.get_proprio()["target_speed"]) == 0.0, "proprioception : vitesse voulue nulle à l'arrêt")
	var hd: Vector3 = C.head_direction()
	var fwd := Vector3(-sin(C.rotation.y), 0.0, -cos(C.rotation.y))
	check(is_equal_approx(hd.length(), 1.0) and hd.dot(fwd) > 0.8, "head_direction : unitaire, vers l'avant (%.2f)" % hd.dot(fwd))
	C.look_at_point(C.global_position + Vector3(0, 0.3, 0) + Vector3(fwd.z, 0.0, -fwd.x) * 1.0, 2.0)
	await physics_frames(40)
	var hd2: Vector3 = C.head_direction()
	check(hd2.dot(Vector3(fwd.z, 0.0, -fwd.x)) > hd.dot(Vector3(fwd.z, 0.0, -fwd.x)) + 0.2, "head_direction suit la tête (regard de côté)")


func _test_deep_water() -> void:
	# Plage de l'étang vers son centre : l'eau devient profonde vers x ≈ 20.
	await _place(18.5, 29.5, -PI * 0.5)
	C.go_to(Vector3(29.0, 0.0, 29.0), "walk")
	var r := await _wait_signal("blocked", 20.0)
	check(not r.is_empty(), "blocage signalé devant l'étang")
	if not r.is_empty():
		check(r[1] == "eau profonde", "raison du blocage : « %s »" % str(r[1]))
	var p: Vector3 = C.global_position
	var depth: float = W.terrain.water_depth_at(p.x, p.z)
	check(depth <= 0.33, "Lumi reste en eau peu profonde (%.2f m)" % depth)
	check(C.get_proprio()["stuck"] == true, "proprioception : bloqué")
	await physics_frames(30)


func _measure_jump(power: float, lift: float) -> Dictionary:
	await _place(-3.0, -14.0, 0.0)
	var y0: float = C.global_position.y
	var top := [y0]
	C.jump(Vector3(0, 0, -1), power, lift)
	var r := await _wait_signal("jump_finished", 5.0, func() -> void: top[0] = maxf(top[0], C.global_position.y))
	var res: Dictionary = r[0] if not r.is_empty() else {}
	res["measured_apex"] = float(top[0]) - y0
	await physics_frames(20)
	return res


func _test_jump_apex() -> void:
	var low := await _measure_jump(0.3, 0.2)
	var high := await _measure_jump(0.3, 0.8)
	check(not low.is_empty() and not high.is_empty(), "sauts terminés (jump_finished)")
	check(float(high["measured_apex"]) > float(low["measured_apex"]) + 0.2,
		"lift plus grand → apogée plus haute (%.3f > %.3f)" % [high["measured_apex"], low["measured_apex"]])
	for pair in [[low, 0.2], [high, 0.8]]:
		var res: Dictionary = pair[0]
		var pred: Dictionary = CS.predict_jump(0.3, float(pair[1]))
		check_near(float(res["measured_apex"]), float(pred["apex"]), float(pred["apex"]) * 0.1,
			"apogée simulée ≈ predict_jump (lift %.1f)" % float(pair[1]))
	check(str(low.get("landed_on", "")) == "ground", "atterrissage sur le sol")
	var pj: Dictionary = CS.predict_jump(1.0, 1.0)
	check_near(float(pj["v_h"]), 3.2, 1e-4, "v_h = 0,6 + 2,6·power")
	check_near(float(pj["v_y"]), 4.2, 1e-4, "v_y = 1,6 + 2,6·lift")


func _test_jump_stump() -> void:
	var stump = W.add_entity("stump", Vector3(-3.0, W.terrain.height_at(-3.0, -16.0), -16.0), "souche_test", 0)
	await _place(-3.0, -14.9, 0.0)
	var h: float = stump.top_height
	var dist := MathX.flat_dist(C.global_position, stump.position()) - 0.05
	var lift := 0.6
	var pj: Dictionary = CS.predict_jump(0.0, lift)
	var vy: float = pj["v_y"]
	var t_land := (vy + sqrt(vy * vy - 2.0 * 9.8 * h)) / 9.8
	var power := clampf((dist / t_land - 0.6) / 2.6, 0.0, 1.0)
	C.jump(Vector3(0, 0, -1), power, lift)
	var r := await _wait_signal("jump_finished", 5.0)
	check(not r.is_empty(), "saut vers la souche terminé")
	if not r.is_empty():
		var res: Dictionary = r[0]
		check(str(res["landed_on"]) == "souche_test", "atterri sur la souche (landed_on = %s)" % str(res["landed_on"]))
		check_near(float(res["height_gain"]), h, 0.06, "gain de hauteur ≈ hauteur de la souche")
		check(res["fell"] == false, "pas de chute")
	await physics_frames(20)
	stump.node.queue_free()
	W.entities.erase("souche_test")
	await physics_frames(5)


func _test_hold() -> void:
	await _place(-3.0, -12.0, 0.0)
	var ball = W.add_entity("ball", C.global_position + Vector3(0, 0.14, -0.4), "balle_test")
	await physics_frames(5)
	C.hold(ball)
	var rb: RigidBody3D = ball.node
	check(rb.freeze and rb.freeze_mode == RigidBody3D.FREEZE_MODE_KINEMATIC, "objet tenu : gelé en mode cinématique")
	check(bool(ball.state.get("held", false)) and C.get_proprio()["holding"] == "balle_test", "objet tenu : état et proprioception")
	var b0 := rb.global_position
	C.go_to(C.global_position + Vector3(0, 0, -1.5), "walk", 0.15)
	await _wait_signal("arrived", 6.0)
	await physics_frames(10)
	check(rb.global_position.distance_to(b0) > 1.0, "l'objet suit les mains (%.2f m)" % rb.global_position.distance_to(b0))
	check(rb.global_position.distance_to(C.global_position) < 0.5, "l'objet reste près de Lumi")
	var b1 := rb.global_position
	C.release_held(Vector3(0, 0.6, -1.6))
	await physics_frames(40)
	check(C.held == null and not rb.freeze, "relâché : dégelé, mains vides")
	check(rb.global_position.distance_to(b1) > 0.4, "relâché avec la vitesse donnée (%.2f m)" % rb.global_position.distance_to(b1))
	rb.queue_free()
	W.entities.erase("balle_test")
	await physics_frames(5)


func _test_perform() -> void:
	await _place(-3.0, -12.0, 0.0)
	var near_e = W.add_entity("stump", Vector3(-3.0, W.terrain.height_at(-3.0, -12.8), -12.8), "souche_proche", 1)
	var far_e = W.add_entity("pebble", Vector3(-3.0, W.terrain.height_at(-3.0, -9.0) + 0.05, -9.0), "caillou_loin", 0)
	await physics_frames(10)
	var res: Dictionary = await C.perform("touch", near_e)
	check(res.has("v") and (res["v"] as PackedFloat32Array).size() == 10, "perform(touch) : vecteur de 10 effets")
	check(str(res.get("fail", "?")) == "", "perform(touch) proche : réussi")
	check((res["v"] as PackedFloat32Array)[9] > 0.5, "perform(touch) : but moteur atteint")
	var far: Dictionary = await C.perform("touch", far_e)
	check(str(far.get("fail", "")) == "trop loin", "perform(touch) lointain : « trop loin »")
	var look: Dictionary = await C.perform("look", near_e)
	check(str(look.get("fail", "?")) == "", "perform(look) proche : réussi")
	check(C.get_proprio()["pose"] != "act", "fin du geste : pose rendue")
