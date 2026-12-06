extends LumiTest
## Animateur de Lumi : aucune valeur non finie et variations de pose bornées d'une image à
## l'autre pendant les transitions (marche, course, arrêt, poses, gestes, émotions, saut).

const MAX_POS := 0.04     ## m par image (60 i/s)
## Pieds : en phase d'envol, un pied avance jusqu'à 1,5 × la vitesse de course par rapport aux
## hanches (2,4 m/s → 0,06 m/image) ; c'est un mouvement réel, pas une discontinuité.
const MAX_FOOT := 0.07
const MAX_ANG := 0.4      ## rad par image
const MAX_SQUASH := 0.08

var W = null
var C = null
var A = null
var prev := PackedFloat32Array()
var worst := {}
var nan_frames := 0
var frames_seen := 0


func run() -> void:
	W = load("res://tests/lib/stub_world.gd").new()
	root.add_child(W)
	W.build()
	C = load("res://src/creature/creature.gd").new()
	W.add_child(C)
	C.setup(W)
	A = C.anim
	C.teleport(Vector3(-3.0, W.terrain.height_at(-3.0, -12.0) + 0.03, -12.0), 0.0)
	await _watch(0.6)
	C.go_to(Vector3(-3.0, 0.0, -15.0), "walk", 0.2)
	await _watch(1.5)
	C.go_to(Vector3(-3.0, 0.0, -19.0), "run", 0.2)
	await _watch(1.2)
	C.stop()
	await _watch(0.8)
	C.go_to(Vector3(-3.0, 0.0, -17.0), "sneak", 0.2)
	await _watch(1.0)
	C.stop()
	C.sit_down()
	await _watch(1.0)
	C.lie_down()
	await _watch(1.5)
	C.sleep()
	await _watch(2.0)
	C.wake_up()
	await _watch(2.2)
	C.stand_up()
	await _watch(0.6)
	for g in A.GESTURES.keys():
		C.play_gesture(g)
		await _watch(0.45)
	await _watch(1.0)
	for m in ["joy", "sadness", "surprise", "curiosity", "frustration", "calm", "excitement", "attachment", "fatigue"]:
		var mood := {"valence": 0.0, "arousal": 0.5}
		mood[m] = 1.0
		C.mood = mood
		await _watch(0.9)
	C.mood = {}
	C.jump(Vector3(0, 0, -1), 0.4, 0.5)
	await _watch(1.4)
	C.look_at_point(C.global_position + Vector3(2.0, 0.3, 0.5), 1.0)
	C.speak(1.0)
	await _watch(1.2)
	for i in 30:
		C.set_mouth_level(0.5 + 0.5 * sin(i * 0.7))
		await _watch(1.0 / 60.0)
	check(frames_seen > 1000, "images observées : %d" % frames_seen)
	check(nan_frames == 0, "aucune valeur non finie (%d images fautives)" % nan_frames)
	var names := {A.BASE_X: "BASE_X", A.HIP_Y: "HIP_Y", A.SQUASH: "SQUASH"}
	var w_pos := 0.0
	var w_ang := 0.0
	var w_sq := 0.0
	var w_foot := 0.0
	for ch in worst:
		var v: float = worst[ch]
		if ch == A.SQUASH:
			w_sq = maxf(w_sq, v)
		elif ch in [A.FOOT_L_X, A.FOOT_L_Y, A.FOOT_L_Z, A.FOOT_R_X, A.FOOT_R_Y, A.FOOT_R_Z]:
			w_foot = maxf(w_foot, v)
		elif ch in A.ANGLES:
			w_ang = maxf(w_ang, v)
		else:
			w_pos = maxf(w_pos, v)
	check(w_pos <= MAX_POS, "variation de position bornée (max %.4f m/image)" % w_pos)
	check(w_foot <= MAX_FOOT, "variation de position des pieds bornée (max %.4f m/image)" % w_foot)
	check(w_ang <= MAX_ANG, "variation d'angle bornée (max %.3f rad/image)" % w_ang)
	check(w_sq <= MAX_SQUASH, "variation d'écrasement bornée (max %.4f/image)" % w_sq)
	var fin := true
	for n in [C.body.base, C.body.hips, C.body.torso, C.body.neck, C.body.arms[0], C.body.feet[1], C.body.legs[0]]:
		var t: Transform3D = n.transform
		if not (t.origin.is_finite() and t.basis.x.is_finite() and t.basis.y.is_finite() and t.basis.z.is_finite()):
			fin = false
	check(fin, "transformations des pivots finies")


func _watch(seconds: float) -> void:
	var n := maxi(1, int(round(seconds * 60.0)))
	for i in n:
		await process_frame
		_sample()


func _sample() -> void:
	var out: PackedFloat32Array = A.out
	frames_seen += 1
	if not A.is_finite_pose():
		nan_frames += 1
	if prev.size() == out.size():
		for ch in A.FACE_FIRST:
			var d: float
			if ch in A.ANGLES:
				d = absf(angle_difference(prev[ch], out[ch]))
			else:
				d = absf(out[ch] - prev[ch])
			worst[ch] = maxf(float(worst.get(ch, 0.0)), d)
	prev = out.duplicate()
