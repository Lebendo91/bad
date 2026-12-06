class_name CreatureAnimator
extends Node
## Animation procédurale de Lumi, par couches, sans squelette ni images clés.
##
## Chaque canal (position ou angle d'un pivot, paramètre du visage) est la somme :
##  - d'une cible de posture (pose, émotion, regard, objet tenu, saut…) suivie par un ressort
##    amorti (MathX.spring) : un changement d'état ne fait jamais « sauter » la pose ;
##  - de couches ajoutées directement (cycle de marche, respiration, micro-mouvements, gestes),
##    toujours multipliées par des poids lissés (fondus de 0,15 à 0,3 s pour les gestes).
## Conventions (radians) : tangage > 0 = vers le haut / l'arrière ; lacet > 0 = vers la gauche ;
## roulis > 0 = sommet vers la gauche. Bras : tangage > 0 = vers l'avant, roulis > 0 = écarté,
## lacet > 0 = vers l'intérieur. Pieds : X > 0 = vers l'extérieur, tangage > 0 = pointe levée.
## Creature écrit les entrées puis appelle update(dt) à chaque image.

signal foot_planted(side: int, pos: Vector3)

enum {
	BASE_X, BASE_Y, BASE_Z, BASE_PITCH, BASE_YAW, BASE_ROLL,
	HIP_X, HIP_Y, HIP_Z, HIP_PITCH, HIP_YAW, HIP_ROLL, SQUASH,
	HEAD_PITCH, HEAD_YAW, HEAD_ROLL, SHOULDER_Y,
	ARM_L_PITCH, ARM_L_YAW, ARM_L_ROLL, ARM_R_PITCH, ARM_R_YAW, ARM_R_ROLL,
	FOOT_L_X, FOOT_L_Y, FOOT_L_Z, FOOT_L_PITCH, FOOT_R_X, FOOT_R_Y, FOOT_R_Z, FOOT_R_PITCH,
	EYE_OPEN, EYE_SMILE, EYE_SIZE, GAZE_X, GAZE_Y, BROW_ALPHA, BROW_ANGLE, BROW_RAISE,
	MOUTH_OPEN, MOUTH_CURVE, MOUTH_WIDTH, MOUTH_ROUND, BLUSH,
	CH_COUNT,
}
const FACE_FIRST := EYE_OPEN
const ANGLES := [BASE_PITCH, BASE_YAW, BASE_ROLL, HIP_PITCH, HIP_YAW, HIP_ROLL, HEAD_PITCH, HEAD_YAW, HEAD_ROLL,
	ARM_L_PITCH, ARM_L_YAW, ARM_L_ROLL, ARM_R_PITCH, ARM_R_YAW, ARM_R_ROLL, FOOT_L_PITCH, FOOT_R_PITCH]
const NEUTRAL := {EYE_OPEN: 1.0, EYE_SIZE: 1.0, MOUTH_WIDTH: 1.0, MOUTH_CURVE: 0.3, BLUSH: 0.3,
	ARM_L_ROLL: 0.16, ARM_R_ROLL: 0.16, ARM_L_PITCH: 0.06, ARM_R_PITCH: 0.06}
const COMMITTED := ["spin"]   ## gestes jamais coupés par le suivant
const GESTURES := {"wave": 1.6, "nod": 0.9, "shake_head": 1.0, "shrug": 1.1, "hop": 0.75, "stretch": 1.9,
	"yawn": 2.0, "look_around": 2.4, "spin": 1.0, "surprise": 0.9, "happy_bounce": 1.3, "sad_slump": 1.8,
	"shiver": 1.2, "sniff_air": 1.4, "point": 1.4, "clap": 1.3}
const MOOD_KEYS := ["valence", "arousal", "joy", "sadness", "surprise", "curiosity", "frustration", "calm",
	"excitement", "attachment", "fatigue"]

# --- Entrées (écrites par Creature) -----------------------------------------------------------
var body: CreatureBody
var speed := 0.0                 ## vitesse horizontale réelle (m/s)
var local_accel := Vector3.ZERO  ## accélération horizontale dans le repère du corps
var turn_rate := 0.0             ## vitesse de rotation (rad/s)
var pace := "walk"
var on_floor := true
var vertical_speed := 0.0
var water_depth := 0.0
var pose := "stand"              ## stand | sit | sit_on | lie | sleep
var held_radius := -1.0          ## < 0 : mains vides
var mood := {}
var wet := 0.0

# --- Sorties -----------------------------------------------------------------------------------
var out := PackedFloat32Array()  ## valeur finale de chaque canal
var held_tilt := 0.0             ## inclinaison de l'objet tenu (verser)
var steps_enabled := true        ## émettre foot_planted

var cur := PackedFloat32Array()
var vel := PackedFloat32Array()
var tgt := PackedFloat32Array()
var add := PackedFloat32Array()
var _freq := PackedFloat32Array()
var _zeta := PackedFloat32Array()

var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _m := {}
var _phase := 0.0
var _breath := 0.0
var _stomp := 0.0
var _w_move := 0.0
var _w_run := 0.0
var _w_sneak := 0.0
var _w_wade := 0.0
var _w_hold := 0.0
var _w_look := 0.0
var _w_stomp := 0.0
var _gestures: Array[Dictionary] = []
var _look_point := Vector3.ZERO
var _look_until := -1.0
var _glance := Vector2.ZERO
var _glance_until := -1.0
var _next_glance := 2.0
var _glance_cam := false
var _blink_t := -1.0
var _blink_len := 0.16
var _next_blink := 1.5
var _shift := 0.0
var _next_shift := 3.0
var _next_yawn := 9.0
var _prev_surprise := 0.0
var _jump_phase := ""
var _jump_t := 0.0
var _mouth_level := 0.0
var _mouth_t := -10.0
var _speak_until := -1.0
var _mouth_s := 0.0
var _sec_init := false
var _sprout_prev := Vector3.ZERO
var _sprout_vel := Vector3.ZERO
var _sprout_acc := Vector3.ZERO
var _sprout := Vector4.ZERO      ## (tangage, vitesse, roulis, vitesse)
var _scarf_prev := Vector3.ZERO
var _scarf_vel := Vector3.ZERO
var _scarf := PackedFloat32Array([0, 0, 0, 0, 0, 0, 0, 0])
var _wet_shown := -1.0


func _init() -> void:
	name = "CreatureAnimator"
	_rng.seed = 7311
	out.resize(CH_COUNT)
	cur.resize(CH_COUNT)
	vel.resize(CH_COUNT)
	tgt.resize(CH_COUNT)
	add.resize(CH_COUNT)
	_freq.resize(CH_COUNT)
	_zeta.resize(CH_COUNT)
	for i in CH_COUNT:
		var f := 3.2
		var z := 0.85
		if i <= BASE_ROLL:
			f = 2.4
			z = 0.9
		elif i == HIP_Y:
			f = 4.5
			z = 0.75
		elif i == SQUASH:
			f = 4.2
			z = 0.42
		elif i >= HEAD_PITCH and i <= HEAD_ROLL:
			f = 2.8
			z = 0.78
		elif i >= ARM_L_PITCH and i <= ARM_R_ROLL:
			f = 3.6
			z = 0.62
		elif i >= FOOT_L_X and i <= FOOT_R_PITCH:
			f = 6.0
			z = 0.95
		elif i == GAZE_X or i == GAZE_Y:
			f = 9.0
			z = 1.0
		elif i == BLUSH:
			f = 1.2
			z = 1.0
		elif i >= FACE_FIRST:
			f = 6.5
			z = 1.0
		_freq[i] = f
		_zeta[i] = z
	for k in NEUTRAL:
		cur[k] = NEUTRAL[k]
		out[k] = NEUTRAL[k]
	for k in MOOD_KEYS:
		_m[k] = 0.0


# --- Commandes ---------------------------------------------------------------------------------

## Joue un geste du contrat §3 (fondu d'entrée et de sortie, l'ancien geste s'efface).
func play_gesture(gname: String, params := {}) -> float:
	var dur: float = GESTURES.get(gname, 0.0)
	if dur <= 0.0:
		return 0.0
	_start(gname, dur, params)
	return dur


## Geste d'action sur un objet (perform) : verbe, durée, point visé (global).
func play_action(verb: String, dur: float, point: Vector3, params := {}) -> void:
	var p := params.duplicate()
	p["point"] = point
	_start("act_" + verb, dur, p)


func _start(gname: String, dur: float, params: Dictionary) -> void:
	for g in _gestures:
		# Un tour sur soi-même va jusqu'au bout : l'interrompre ferait sauter l'orientation.
		if not g.has("release") and not (str(g["name"]) in COMMITTED):
			g["release"] = _t
	_gestures.append({"name": gname, "t": 0.0, "dur": dur, "p": params})


func is_gesturing() -> bool:
	for g in _gestures:
		if not g.has("release"):
			return true
	return false


func look_at_point(p: Vector3, duration := 1.5) -> void:
	_look_point = p
	_look_until = _t + maxf(duration, 0.05)


func clear_look() -> void:
	_look_until = -1.0


func jump_phase(phase: String) -> void:
	_jump_phase = phase
	_jump_t = 0.0
	if phase == "land":
		vel[SQUASH] += 2.2
		vel[HIP_Y] -= 0.35


func speak(duration: float) -> void:
	_speak_until = _t + duration


func set_mouth_level(level: float) -> void:
	_mouth_level = clampf(level, 0.0, 1.0)
	_mouth_t = _t


# --- Mise à jour -------------------------------------------------------------------------------

func update(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.1)
	if dt <= 0.0:
		return
	_t += dt
	_smooth_mood(dt)
	tgt.fill(0.0)
	add.fill(0.0)
	for k in NEUTRAL:
		tgt[k] = NEUTRAL[k]
	held_tilt = 0.0
	_layer_pose()
	_layer_locomotion(dt)
	_layer_breath(dt)
	_layer_idle(dt)
	_layer_emotion(dt)
	_layer_look(dt)
	_layer_hold(dt)
	_layer_jump(dt)
	_layer_speech(dt)
	for i in CH_COUNT:
		var s := MathX.spring(cur[i], vel[i], tgt[i], _freq[i], _zeta[i], dt)
		cur[i] = s.x
		vel[i] = s.y
	_layer_gestures(dt)
	for i in CH_COUNT:
		out[i] = cur[i] + add[i]
	out[BASE_YAW] = wrapf(out[BASE_YAW], -PI, PI)
	if body:
		_apply(dt)


func _smooth_mood(dt: float) -> void:
	for k in MOOD_KEYS:
		var v := float(mood.get(k, 0.0))
		if is_nan(v):
			v = 0.0
		_m[k] = MathX.damp(float(_m[k]), v, 2.5, dt)
	var s := float(mood.get("surprise", 0.0))
	if s > _prev_surprise + 0.3 and pose == "stand":
		play_gesture("surprise")
	if s < _prev_surprise or s > _prev_surprise + 0.3:
		_prev_surprise = s
	if s < 0.05:
		_prev_surprise = 0.0


func _mv(k: String) -> float:
	return float(_m[k])


# --- Couches -----------------------------------------------------------------------------------

func _layer_pose() -> void:
	match pose:
		"sit", "sit_on":
			tgt[HIP_Y] = -0.088
			tgt[HIP_PITCH] = 0.12
			tgt[HEAD_PITCH] = -0.04
			for side in 2:
				var f := FOOT_L_X + side * 4
				var a := ARM_L_PITCH + side * 3
				tgt[a] = 0.32
				tgt[a + 2] = 0.34
				tgt[f] = 0.012
				if pose == "sit":
					tgt[f + 1] = 0.006
					tgt[f + 2] = -0.105
					tgt[f + 3] = 0.95
				else:
					tgt[f + 1] = -0.05
					tgt[f + 2] = -0.075
					tgt[f + 3] = 0.35
		"lie":
			tgt[BASE_PITCH] = 1.18
			tgt[BASE_Y] = 0.105
			tgt[BASE_Z] = -0.06
			tgt[HIP_Y] = -0.02
			tgt[HEAD_PITCH] = -0.32
			tgt[ARM_L_PITCH] = 0.45
			tgt[ARM_R_PITCH] = 0.45
			tgt[ARM_L_ROLL] = 0.8
			tgt[ARM_R_ROLL] = 0.8
			tgt[FOOT_L_Z] = -0.02
			tgt[FOOT_R_Z] = -0.02
			tgt[FOOT_L_PITCH] = 0.3
			tgt[FOOT_R_PITCH] = 0.3
		"sleep":
			tgt[BASE_ROLL] = 1.22
			tgt[BASE_Y] = 0.1
			tgt[BASE_X] = 0.06
			tgt[HIP_PITCH] = -0.42
			tgt[HIP_Y] = -0.02
			tgt[HEAD_PITCH] = -0.34
			tgt[HEAD_ROLL] = -0.12
			for side in 2:
				var f := FOOT_L_X + side * 4
				var a := ARM_L_PITCH + side * 3
				tgt[a] = 1.0
				tgt[a + 1] = 0.45
				tgt[a + 2] = 0.0
				tgt[f + 1] = 0.055
				tgt[f + 2] = -0.085
				tgt[f + 3] = 0.5
			tgt[EYE_OPEN] = 0.0
			tgt[MOUTH_CURVE] = 0.22
			tgt[MOUTH_WIDTH] = 0.55
			tgt[BLUSH] = 0.5


func _layer_locomotion(dt: float) -> void:
	var standing := pose == "stand"
	var spd := speed if standing else 0.0
	_w_move = MathX.damp(_w_move, smoothstep(0.04, 0.22, spd) if on_floor else 0.0, 9.0, dt)
	_w_run = MathX.damp(_w_run, smoothstep(1.3, 2.0, spd), 4.0, dt)
	_w_sneak = MathX.damp(_w_sneak, 1.0 if pace == "sneak" and spd > 0.05 else 0.0, 4.0, dt)
	_w_wade = MathX.damp(_w_wade, clampf(water_depth / 0.18, 0.0, 1.0) * _w_move, 3.0, dt)
	var turn_k := smoothstep(0.9, 2.5, absf(turn_rate)) * (1.0 - _w_move) * (1.0 if standing and on_floor else 0.0)
	var stride := lerpf(0.3, 0.46, smoothstep(0.6, 2.4, spd))
	stride = lerpf(stride, 0.28, _w_sneak)
	var freq := clampf(spd / stride, 0.0, 6.0)
	if turn_k > 0.01:
		freq = maxf(freq, 2.2)
	var prev := _phase
	_phase = fposmod(_phase + freq * dt, 1.0)
	var w := maxf(_w_move, turn_k * 0.7)
	# Posture de déplacement (ressorts) : penché en avant, plus encore en courant ou à pas feutrés.
	tgt[HIP_PITCH] += -0.06 * _w_move - 0.14 * _w_run - 0.16 * _w_sneak
	tgt[HIP_Y] += -0.028 * _w_sneak
	tgt[HIP_PITCH] += clampf(local_accel.z * 0.05, -0.22, 0.22)
	tgt[HIP_ROLL] += clampf(-local_accel.x * 0.04, -0.2, 0.2)
	tgt[HEAD_PITCH] += 0.06 * _w_run + 0.1 * _w_sneak
	for side in 2:
		var a := ARM_L_PITCH + side * 3
		tgt[a] = lerpf(tgt[a], 1.05, _w_sneak)
		tgt[a + 1] = lerpf(tgt[a + 1], 0.38, _w_sneak)
		tgt[a + 2] += 0.22 * _w_run + 0.25 * _w_wade
		tgt[a] += 0.2 * _w_wade
	if w < 0.002:
		return
	var stroke := spd / maxf(2.0 * freq, 0.01)
	var lift := lerpf(0.032, 0.048, _w_run) + 0.04 * _w_wade + 0.014 * _w_sneak
	for side in 2:
		var p := fposmod(_phase + 0.5 * float(side), 1.0)
		var pp := fposmod(prev + 0.5 * float(side), 1.0)
		var s := 0.0
		var y := 0.0
		var pitch := 0.0
		if p < 0.5:
			s = lerpf(stroke * 0.5, -stroke * 0.5, p / 0.5)
		else:
			var q := (p - 0.5) / 0.5
			s = lerpf(-stroke * 0.5, stroke * 0.5, q * q * (3.0 - 2.0 * q))
			y = lift * sin(PI * q)
			pitch = -0.32 * sin(TAU * q)
		var f := FOOT_L_X + side * 4
		add[f + 1] += y * w
		add[f + 2] += -s * w
		add[f + 3] += pitch * w
		if pp > 0.85 and p < 0.15 and w > 0.3 and on_floor and steps_enabled and body:
			foot_planted.emit(side, body.feet[side].global_position)
	var bob := (0.011 + 0.016 * _w_run + 0.006 * _mv("joy") - 0.004 * _w_sneak) * (0.5 + 0.5 * cos(TAU * 2.0 * _phase))
	add[HIP_Y] += -bob * w
	add[SQUASH] += 0.045 * _w_run * sin(TAU * 2.0 * _phase) * w
	add[HIP_ROLL] += 0.075 * sin(TAU * _phase) * w * (1.0 - 0.6 * _w_run)
	add[HIP_YAW] += -0.08 * cos(TAU * _phase) * w
	add[HEAD_PITCH] += 0.035 * sin(TAU * 2.0 * _phase) * w
	add[HEAD_ROLL] += -0.04 * sin(TAU * _phase) * w
	var amp := (0.42 + 0.26 * _w_run) * (1.0 - 0.75 * _w_sneak)
	add[ARM_R_PITCH] += amp * cos(TAU * _phase) * w
	add[ARM_L_PITCH] += -amp * cos(TAU * _phase) * w


func _layer_breath(dt: float) -> void:
	var asleep := pose == "sleep"
	var calm := _mv("calm")
	var rate := lerpf(0.3, 0.55, _mv("arousal")) * (1.0 - 0.3 * calm) + 0.25 * _mv("excitement") + 0.2 * _w_run
	if asleep:
		rate = 0.2
	_breath = fposmod(_breath + rate * dt, 1.0)
	var b := sin(TAU * _breath)
	var amp := 0.035 if asleep else 0.016 + 0.01 * calm
	add[SQUASH] += -amp * b
	add[SHOULDER_Y] += 0.004 * b
	add[ARM_L_ROLL] += 0.03 * b
	add[ARM_R_ROLL] += 0.03 * b
	add[HEAD_PITCH] += 0.012 * b


func _layer_idle(dt: float) -> void:
	var idle := (1.0 - _w_move) * (1.0 if pose == "stand" else 0.35)
	# Transfert de poids d'une jambe sur l'autre.
	if _t > _next_shift:
		_next_shift = _t + _rng.randf_range(2.5, 6.5)
		_shift = [-1.0, 0.0, 1.0][_rng.randi() % 3]
	if pose == "stand":
		tgt[HIP_X] += 0.011 * _shift * idle
		tgt[HIP_ROLL] += -0.05 * _shift * idle
		var light := FOOT_L_X if _shift > 0.0 else FOOT_R_X
		if _shift != 0.0:
			tgt[light + 3] += -0.12 * idle
			tgt[light + 1] += 0.004 * idle
	# Micro-mouvements (somme de sinus incommensurables).
	var k := (0.5 + _mv("arousal")) * (1.0 - 0.5 * _mv("calm")) * (0.3 if pose == "sleep" else 1.0)
	add[HEAD_YAW] += 0.045 * k * (sin(_t * 0.71) * 0.6 + sin(_t * 1.37 + 1.3) * 0.4)
	add[HEAD_PITCH] += 0.03 * k * sin(_t * 0.93 + 0.4)
	add[HEAD_ROLL] += 0.03 * k * sin(_t * 0.57 + 2.1)
	add[HIP_ROLL] += 0.01 * k * sin(_t * 0.43 + 0.7)
	add[ARM_L_PITCH] += 0.04 * k * sin(_t * 0.81 + 0.2)
	add[ARM_R_PITCH] += 0.04 * k * sin(_t * 0.77 + 1.9)
	# Coups d'œil.
	if _t > _next_glance and pose != "sleep":
		_next_glance = _t + _rng.randf_range(3.0, 8.0)
		_glance_cam = _rng.randf() < 0.25 + 0.6 * _mv("attachment")
		_glance = Vector2(_rng.randf_range(-0.9, 0.9), _rng.randf_range(-0.2, 0.32))
		_glance_until = _t + _rng.randf_range(0.7, 1.9)
	# Clignements (plus lents quand Lumi est fatigué).
	if _blink_t < 0.0 and _t > _next_blink and pose != "sleep":
		_blink_t = 0.0
		_blink_len = 0.15 + 0.2 * _mv("fatigue")
		_next_blink = _t + _rng.randf_range(1.8, 5.0) * (1.0 - 0.3 * _mv("excitement"))
		if _rng.randf() < 0.15:
			_next_blink = _t + 0.35
	if _blink_t >= 0.0:
		_blink_t += dt
		if _blink_t > _blink_len:
			_blink_t = -1.0


func _layer_emotion(dt: float) -> void:
	var joy := _mv("joy")
	var sad := _mv("sadness")
	var sur := _mv("surprise")
	var cur_ := _mv("curiosity")
	var fru := _mv("frustration")
	var calm := _mv("calm")
	var exc := _mv("excitement")
	var att := _mv("attachment")
	var fat := _mv("fatigue")
	var val := _mv("valence")
	var stand := 1.0 if pose == "stand" else 0.0
	var idle := (1.0 - _w_move) * stand
	# Joie : port de tête relevé, sourire, yeux plissés de bonheur, léger rebond.
	tgt[MOUTH_CURVE] += 0.55 * joy + 0.25 * val - 0.85 * sad - 0.45 * fru + 0.2 * calm + 0.4 * exc + 0.25 * att
	tgt[MOUTH_OPEN] += 0.22 * smoothstep(0.45, 1.0, joy) + 0.45 * sur + 0.25 * exc
	var squint := smoothstep(0.62, 0.95, joy) * (1.0 - 0.6 * _w_look)
	tgt[EYE_SMILE] += squint
	tgt[EYE_OPEN] = lerpf(tgt[EYE_OPEN], 0.08, squint)
	tgt[HEAD_PITCH] += 0.07 * joy - 0.24 * sad - 0.12 * fat - 0.04 * cur_
	tgt[HIP_PITCH] += 0.04 * joy - 0.12 * sad - 0.1 * cur_ - 0.05 * fru + 0.08 * sur
	tgt[HIP_Y] += -0.014 * sad - 0.008 * fat
	add[HIP_Y] += -0.007 * joy * (0.5 + 0.5 * cos(TAU * 2.0 * _t)) * idle
	add[HEAD_ROLL] += 0.06 * joy * sin(TAU * 0.7 * _t) * idle
	# Tristesse : sourcils inquiets, paupières basses, épaules et bras tombants.
	tgt[BROW_ALPHA] += minf(1.0, sad + fru + sur * 0.9 + cur_ * 0.45 + fat * 0.3)
	tgt[BROW_ANGLE] += -0.9 * sad + 0.95 * fru - 0.3 * fat
	tgt[BROW_RAISE] += 0.9 * sur + 0.4 * cur_ - 0.15 * fru
	tgt[EYE_OPEN] += -0.25 * sad - 0.45 * fat - 0.12 * calm + 0.12 * sur - 0.1 * fru
	tgt[SHOULDER_Y] += -0.01 * sad - 0.006 * fat + 0.006 * exc
	for side in 2:
		var a := ARM_L_PITCH + side * 3
		tgt[a + 2] += -0.12 * sad - 0.08 * fat + 0.35 * sur + 0.15 * joy - 0.1 * fru
		tgt[a] += -0.05 * sad + 0.3 * sur - 0.2 * fru
	# Surprise : yeux agrandis, bouche ronde (le sursaut est un geste déclenché au front montant).
	tgt[EYE_SIZE] += 0.3 * sur + 0.08 * cur_ + 0.12 * exc
	tgt[MOUTH_ROUND] += 0.95 * sur + 0.3 * cur_
	tgt[MOUTH_WIDTH] += -0.2 * cur_ - 0.25 * fru - 0.15 * sad
	# Curiosité : tête penchée, buste en avant.
	tgt[HEAD_ROLL] += 0.24 * cur_
	# Frustration : joues gonflées et rouges, piétinement.
	tgt[BLUSH] += 0.25 * fru + 0.55 * att + 0.15 * joy + 0.2 * exc
	_w_stomp = MathX.damp(_w_stomp, smoothstep(0.45, 0.8, fru) * idle, 3.0, dt)
	if _w_stomp > 0.01:
		var prev := _stomp
		_stomp = fposmod(_stomp + 1.25 * dt, 1.0)
		for side in 2:
			var p := fposmod(_stomp + 0.5 * float(side), 1.0)
			var pp := fposmod(prev + 0.5 * float(side), 1.0)
			var lift := 0.0
			if p < 0.32:
				var q := p / 0.32
				lift = sin(PI * pow(q, 0.6)) * 0.04
			add[FOOT_L_Y + side * 4] += lift * _w_stomp
			add[FOOT_L_PITCH + side * 4] += -lift * 3.0 * _w_stomp
			if pp < 0.32 and p >= 0.32 and _w_stomp > 0.4 and steps_enabled and body:
				foot_planted.emit(side, body.feet[side].global_position)
		add[HIP_Y] += -0.01 * _w_stomp * absf(sin(TAU * 2.0 * _stomp))
		add[HIP_ROLL] += 0.05 * _w_stomp * sin(TAU * _stomp)
	# Excitation : petits bonds sur place, bras qui s'agitent.
	var hop_k := smoothstep(0.35, 0.8, exc) * idle
	if hop_k > 0.001:
		var hop := pow(maxf(0.0, sin(TAU * 2.1 * _t)), 2.0)
		add[BASE_Y] += 0.03 * hop * hop_k
		add[SQUASH] += (0.08 * (1.0 - hop) - 0.06 * hop) * hop_k
		add[ARM_L_ROLL] += (0.7 + 0.25 * sin(TAU * 3.0 * _t)) * hop_k
		add[ARM_R_ROLL] += (0.7 + 0.25 * sin(TAU * 3.0 * _t + PI)) * hop_k
	# Fatigue : bâillements de temps en temps.
	if fat > 0.55 and idle > 0.5 and _t > _next_yawn and not is_gesturing():
		_next_yawn = _t + _rng.randf_range(7.0, 16.0)
		play_gesture("yawn")


func _layer_look(dt: float) -> void:
	var point := Vector3.INF
	var direct := Vector2.INF
	var asleep := pose == "sleep"
	if not asleep:
		if _t < _look_until:
			point = _look_point
		elif _t < _glance_until:
			var cam := _camera_pos()
			if _glance_cam and cam != Vector3.INF:
				point = cam
			else:
				direct = _glance
		elif _mv("attachment") > 0.5:
			point = _camera_pos()
	var yaw := 0.0
	var pitch := 0.0
	var has := false
	if point != Vector3.INF and body and body.is_inside_tree():
		var d := body.global_basis.orthonormalized().inverse() * (point - body.neck.global_position)
		if d.length_squared() > 1e-4:
			yaw = atan2(-d.x, -d.z)
			pitch = atan2(d.y, Vector2(d.x, d.z).length())
			has = true
	elif direct != Vector2.INF:
		yaw = direct.x
		pitch = direct.y
		has = true
	_w_look = MathX.damp(_w_look, 1.0 if has else 0.0, 6.0, dt)
	if not has:
		return
	var limit := 0.55 if pose == "lie" else 1.05
	var hy := clampf(yaw, -limit, limit)
	var hp := clampf(pitch, -0.45, 0.5)
	tgt[HEAD_YAW] += hy * _w_look
	tgt[HEAD_PITCH] += hp * _w_look
	tgt[HIP_YAW] += clampf(yaw * 0.18, -0.28, 0.28) * _w_look
	# Les yeux devancent la tête : écart entre la cible et l'orientation actuelle de la tête.
	var eye_yaw := yaw - (cur[HEAD_YAW] + cur[HIP_YAW])
	var eye_pitch := pitch - cur[HEAD_PITCH]
	tgt[GAZE_X] += clampf(-eye_yaw / 0.6, -1.0, 1.0) * _w_look
	tgt[GAZE_Y] += clampf(eye_pitch / 0.45, -1.0, 1.0) * _w_look


func _camera_pos() -> Vector3:
	if body == null or not body.is_inside_tree():
		return Vector3.INF
	var cam := body.get_viewport().get_camera_3d()
	if cam == null:
		return Vector3.INF
	return cam.global_position


func _layer_hold(dt: float) -> void:
	_w_hold = MathX.damp(_w_hold, 1.0 if held_radius >= 0.0 else 0.0, 8.0, dt)
	if _w_hold < 0.001:
		return
	var r := maxf(held_radius, 0.0)
	for side in 2:
		var a := ARM_L_PITCH + side * 3
		tgt[a] = lerpf(tgt[a], 1.12, _w_hold)
		tgt[a + 1] = lerpf(tgt[a + 1], clampf(0.62 - r * 2.4, 0.08, 0.6), _w_hold)
		tgt[a + 2] = lerpf(tgt[a + 2], 0.1 + r * 0.6, _w_hold)
	tgt[HIP_PITCH] += 0.04 * _w_hold


func _layer_jump(dt: float) -> void:
	if _jump_phase == "":
		return
	_jump_t += dt
	match _jump_phase:
		"crouch":
			tgt[HIP_Y] += -0.05
			tgt[SQUASH] += 0.2
			tgt[HIP_PITCH] += -0.18
			tgt[HEAD_PITCH] += 0.06
			tgt[BROW_ALPHA] += 0.5
			tgt[BROW_ANGLE] += 0.35
			for side in 2:
				var a := ARM_L_PITCH + side * 3
				tgt[a] = -0.7
				tgt[a + 2] = 0.32
		"air":
			var rising := vertical_speed > 0.3
			tgt[EYE_SIZE] += 0.12
			tgt[MOUTH_OPEN] += 0.3
			tgt[MOUTH_ROUND] += 0.45
			for side in 2:
				var a := ARM_L_PITCH + side * 3
				var f := FOOT_L_X + side * 4
				if rising:
					tgt[a] = 1.5
					tgt[a + 2] = 0.85
					tgt[f + 1] += 0.035
					tgt[f + 2] += 0.02
				else:
					tgt[a] = 0.55
					tgt[a + 2] = 1.25
					tgt[f + 2] += -0.015
			tgt[SQUASH] += -0.11 if rising else -0.04
			tgt[HIP_PITCH] += 0.05 if rising else -0.06
		"land":
			tgt[SQUASH] += 0.2
			tgt[HIP_Y] += -0.045
			tgt[ARM_L_ROLL] += 0.5
			tgt[ARM_R_ROLL] += 0.5
			if _jump_t > 0.2:
				_jump_phase = ""


func _layer_speech(dt: float) -> void:
	var lvl := 0.0
	if _t - _mouth_t < 0.2:
		lvl = _mouth_level
	elif _t < _speak_until:
		var syl := 0.5 + 0.5 * sin(_t * 17.0) * sin(_t * 6.3 + 1.1)
		lvl = clampf(syl * 0.9, 0.0, 0.85)
	_mouth_s = MathX.damp(_mouth_s, lvl, 25.0, dt)
	add[MOUTH_OPEN] += _mouth_s * 0.75
	add[MOUTH_ROUND] += _mouth_s * 0.2


# --- Gestes -------------------------------------------------------------------------------------

func _layer_gestures(dt: float) -> void:
	var keep: Array[Dictionary] = []
	for g in _gestures:
		g["t"] = float(g["t"]) + dt
		var t: float = g["t"]
		var dur: float = g["dur"]
		var fi := minf(0.2, dur * 0.25)
		var fo := minf(0.28, dur * 0.3)
		var w := smoothstep(0.0, fi, t) * smoothstep(0.0, fo, dur - t)
		if g.has("release"):
			w *= 1.0 - smoothstep(0.0, 0.22, _t - float(g["release"]))
		if t >= dur or (g.has("release") and _t - float(g["release"]) > 0.22):
			continue
		keep.append(g)
		_eval_gesture(g, clampf(t / dur, 0.0, 1.0), t, w)
	_gestures = keep


func _a(ch: int, v: float) -> void:
	add[ch] += v


## Mélange vers une valeur absolue (par-dessus les couches précédentes).
func _to(ch: int, v: float, w: float) -> void:
	add[ch] += (v - (cur[ch] + add[ch])) * clampf(w, 0.0, 1.0)


static func _env(u: float, a: float, b: float, c: float, d: float) -> float:
	return smoothstep(a, b, u) * (1.0 - smoothstep(c, d, u))


static func _bump(u: float, a: float, b: float) -> float:
	if u <= a or u >= b:
		return 0.0
	var s := sin(PI * (u - a) / (b - a))
	return s * s


## Angles (tangage, roulis vers l'extérieur) pour pointer le bras `side` vers un point global.
func _reach(side: int, point: Vector3) -> Vector2:
	if body == null or not body.is_inside_tree() or point == Vector3.INF:
		return Vector2(1.2, 0.2)
	var sh := body.shoulders[side]
	var d := sh.global_basis.orthonormalized().inverse() * (point - sh.global_position)
	if d.length_squared() < 1e-6:
		return Vector2(1.2, 0.2)
	d = d.normalized()
	var p := atan2(-d.z, -d.y)
	var r := asin(clampf(d.x, -1.0, 1.0)) * (1.0 if side == 1 else -1.0)
	return Vector2(clampf(p, -1.0, 2.9), clampf(r, -0.4, 1.4))


func _arms_to(point: Vector3, w: float, yaw_in := 0.15, sides := [0, 1]) -> void:
	for side in sides:
		var r := _reach(side, point)
		var a := ARM_L_PITCH + int(side) * 3
		_to(a, r.x, w)
		_to(a + 1, yaw_in, w)
		_to(a + 2, maxf(r.y, -0.1), w)


func _eval_gesture(g: Dictionary, u: float, t: float, w: float) -> void:
	var gn: String = g["name"]
	var prm: Dictionary = g["p"]
	var pt: Vector3 = prm.get("point", Vector3.INF)
	var e := _env(u, 0.0, 0.18, 0.82, 1.0) * w
	match gn:
		"wave":
			_to(ARM_R_ROLL, 2.35, e)
			_to(ARM_R_PITCH, 0.35, e)
			_a(ARM_R_ROLL, 0.32 * sin(t * TAU * 2.6) * _env(u, 0.15, 0.25, 0.75, 0.85) * w)
			_a(HEAD_ROLL, -0.12 * e)
			_a(HIP_ROLL, -0.04 * e)
			_a(MOUTH_CURVE, 0.4 * e)
			_a(MOUTH_OPEN, 0.22 * e)
		"nod":
			_a(HEAD_PITCH, (-0.3 * _bump(u, 0.05, 0.45) - 0.22 * _bump(u, 0.45, 0.85)) * w)
			_a(HIP_PITCH, -0.04 * _bump(u, 0.05, 0.85) * w)
			_a(MOUTH_CURVE, 0.2 * e)
		"shake_head":
			var s := sin(u * TAU * 3.0)
			_a(HEAD_YAW, 0.38 * s * e)
			_a(HIP_YAW, -0.07 * s * e)
			_a(EYE_OPEN, -0.3 * e)
			_a(MOUTH_CURVE, -0.35 * e)
			_a(BROW_ALPHA, 0.6 * e)
			_a(BROW_ANGLE, -0.3 * e)
		"shrug":
			var s := _env(u, 0.0, 0.25, 0.65, 1.0) * w
			_a(SHOULDER_Y, 0.022 * s)
			for side in 2:
				var a := ARM_L_PITCH + side * 3
				_a(a, 0.35 * s)
				_a(a + 1, -0.3 * s)
				_a(a + 2, 0.55 * s)
			_a(HEAD_ROLL, 0.18 * s)
			_a(MOUTH_CURVE, -0.45 * s)
			_a(MOUTH_WIDTH, -0.15 * s)
			_a(BROW_RAISE, 0.8 * s)
			_a(BROW_ALPHA, 0.8 * s)
			_a(BROW_ANGLE, -0.3 * s)
		"hop":
			_hop(u, 0.11, w)
			_a(MOUTH_OPEN, 0.3 * e)
			_a(MOUTH_CURVE, 0.4 * e)
		"stretch":
			var s := _env(u, 0.0, 0.25, 0.7, 1.0) * w
			_to(ARM_L_ROLL, 2.75, s)
			_to(ARM_R_ROLL, 2.75, s)
			_to(ARM_L_PITCH, 0.3, s)
			_to(ARM_R_PITCH, 0.3, s)
			_a(SQUASH, -0.14 * s)
			_a(HIP_PITCH, 0.12 * s + 0.03 * sin(t * TAU * 5.0) * _bump(u, 0.35, 0.65) * w)
			_a(HEAD_PITCH, 0.25 * s)
			_a(FOOT_L_PITCH, -0.3 * s)
			_a(FOOT_R_PITCH, -0.3 * s)
			_a(EYE_OPEN, -1.0 * s)
			_a(MOUTH_OPEN, 0.55 * s)
			_a(MOUTH_ROUND, 0.6 * s)
		"yawn":
			var s := _env(u, 0.0, 0.3, 0.7, 1.0) * w
			_a(HEAD_PITCH, 0.28 * s)
			_a(MOUTH_OPEN, 1.0 * s)
			_a(MOUTH_ROUND, 0.65 * s)
			_a(EYE_OPEN, -1.0 * s)
			_a(BROW_RAISE, 0.5 * s)
			_a(BROW_ALPHA, 0.4 * s)
			_a(BROW_ANGLE, -0.4 * s)
			_to(ARM_R_PITCH, 2.1, s * 0.9)
			_to(ARM_R_YAW, 0.75, s * 0.9)
			_to(ARM_R_ROLL, 0.2, s * 0.9)
			_a(SQUASH, -0.06 * s)
			_a(HIP_PITCH, 0.06 * s)
		"look_around":
			_a(HEAD_YAW, 0.85 * (_bump(u, 0.02, 0.5) - _bump(u, 0.45, 0.98)) * w)
			_a(GAZE_X, -0.8 * (_bump(u, 0.0, 0.42) - _bump(u, 0.4, 0.9)) * w)
			_a(HEAD_PITCH, 0.08 * e)
			_a(EYE_SIZE, 0.06 * e)
			_a(BROW_RAISE, 0.3 * e)
			_a(BROW_ALPHA, 0.3 * e)
		"spin":
			# Rotation absolue (non pondérée) : 0 et 2π donnent la même orientation.
			var s := u * u * u * (u * (u * 6.0 - 15.0) + 10.0)
			_a(BASE_YAW, TAU * s)
			_a(BASE_Y, 0.03 * sin(PI * u))
			_a(ARM_L_ROLL, 1.2 * e)
			_a(ARM_R_ROLL, 1.2 * e)
			_a(MOUTH_OPEN, 0.35 * e)
			_a(EYE_SMILE, 0.8 * e)
			_a(EYE_OPEN, -0.85 * e)
		"surprise":
			var s := _env(u, 0.0, 0.06, 0.55, 1.0) * w
			_a(BASE_Y, 0.05 * _bump(u, 0.0, 0.35) * w)
			_a(HIP_Z, 0.02 * s)
			_a(HIP_PITCH, 0.12 * s)
			_a(SQUASH, -0.1 * _bump(u, 0.0, 0.3) * w)
			for side in 2:
				_a(ARM_L_PITCH + side * 3, 0.5 * s)
				_a(ARM_L_ROLL + side * 3, 1.0 * s)
			_a(EYE_SIZE, 0.32 * s)
			_a(EYE_OPEN, 0.2 * s)
			_a(MOUTH_ROUND, 1.0 * s)
			_a(MOUTH_OPEN, 0.55 * s)
			_a(BROW_RAISE, 1.0 * s)
			_a(BROW_ALPHA, 1.0 * s)
		"happy_bounce":
			var s := _env(u, 0.0, 0.08, 0.85, 1.0) * w
			var b := absf(sin(u * PI * 3.0))
			_a(BASE_Y, 0.055 * b * s)
			_a(SQUASH, (0.12 * (1.0 - b) - 0.06 * b) * s)
			_a(ARM_L_ROLL, (1.6 + 0.3 * sin(t * TAU * 3.0)) * s)
			_a(ARM_R_ROLL, (1.6 + 0.3 * sin(t * TAU * 3.0 + PI)) * s)
			_a(EYE_SMILE, 1.0 * s)
			_to(EYE_OPEN, 0.06, s)
			_a(MOUTH_OPEN, 0.45 * s)
			_a(MOUTH_CURVE, 0.6 * s)
			_a(BLUSH, 0.3 * s)
		"sad_slump":
			var s := _env(u, 0.0, 0.35, 0.75, 1.0) * w
			_a(HIP_Y, -0.015 * s)
			_a(HIP_PITCH, -0.15 * s)
			_a(HEAD_PITCH, -0.3 * s)
			_a(SHOULDER_Y, -0.012 * s)
			_a(ARM_L_ROLL, -0.12 * s)
			_a(ARM_R_ROLL, -0.12 * s)
			_a(MOUTH_CURVE, -0.8 * s)
			_a(BROW_ALPHA, 1.0 * s)
			_a(BROW_ANGLE, -0.9 * s)
			_a(EYE_OPEN, -0.35 * s)
			_a(SQUASH, 0.06 * _bump(u, 0.3, 0.7) * w)
		"shiver":
			var s := _env(u, 0.0, 0.1, 0.8, 1.0) * w
			var q := sin(t * TAU * 11.0)
			_a(HIP_ROLL, 0.05 * q * s)
			_a(HIP_YAW, 0.07 * sin(t * TAU * 9.0) * s)
			_a(HEAD_ROLL, -0.05 * q * s)
			_a(HEAD_YAW, -0.06 * sin(t * TAU * 9.0 + 1.0) * s)
			for side in 2:
				var a := ARM_L_PITCH + side * 3
				_to(a, 0.9, s)
				_to(a + 1, 0.55, s)
				_to(a + 2, 0.05, s)
			_a(SQUASH, 0.05 * s)
			_a(EYE_OPEN, -0.6 * s)
			_a(MOUTH_CURVE, -0.3 * s)
			_a(MOUTH_WIDTH, -0.2 * s)
			_a(BROW_ANGLE, -0.5 * s)
			_a(BROW_ALPHA, 0.7 * s)
		"sniff_air":
			var s := _env(u, 0.0, 0.2, 0.8, 1.0) * w
			_a(HEAD_PITCH, 0.3 * s + 0.05 * sin(t * TAU * 6.0) * s)
			_a(HIP_PITCH, 0.05 * s)
			_a(EYE_OPEN, -0.55 * s)
			_a(MOUTH_ROUND, 0.5 * s)
			_a(MOUTH_WIDTH, -0.3 * s)
			_a(SQUASH, -0.04 * sin(t * TAU * 3.0) * s)
		"point":
			var target := pt if pt != Vector3.INF else (_look_point if _t < _look_until else Vector3.INF)
			var r := _reach(1, target) if target != Vector3.INF else Vector2(1.45, 0.25)
			_to(ARM_R_PITCH, r.x, e)
			_to(ARM_R_ROLL, maxf(r.y, 0.0), e)
			_to(ARM_R_YAW, 0.0, e)
			_a(HIP_PITCH, -0.04 * e)
			_a(EYE_SIZE, 0.08 * e)
			_a(MOUTH_ROUND, 0.4 * e)
			_a(MOUTH_OPEN, 0.25 * e)
		"clap":
			var s := _env(u, 0.0, 0.15, 0.85, 1.0) * w
			var c := 0.5 + 0.5 * cos(t * TAU * 3.5)
			for side in 2:
				var a := ARM_L_PITCH + side * 3
				_to(a, 1.25, s)
				_to(a + 1, lerpf(0.75, 0.12, c), s)
				_to(a + 2, 0.05, s)
			_a(EYE_SMILE, 0.8 * s)
			_to(EYE_OPEN, 0.1, s)
			_a(MOUTH_OPEN, 0.4 * s)
			_a(MOUTH_CURVE, 0.5 * s)
			_a(BASE_Y, 0.01 * absf(sin(t * TAU * 1.75)) * s)
		_:
			_eval_action(gn, u, t, w, pt)


func _hop(u: float, height: float, w: float) -> void:
	_a(HIP_Y, -0.04 * _bump(u, 0.0, 0.32) * w)
	_a(SQUASH, (0.18 * _bump(u, 0.0, 0.3) - 0.12 * _bump(u, 0.18, 0.42) + 0.2 * _bump(u, 0.66, 0.94)) * w)
	var air := clampf((u - 0.2) / 0.5, 0.0, 1.0)
	_a(BASE_Y, height * sin(PI * air) * w)
	_a(FOOT_L_Y, 0.03 * _bump(u, 0.25, 0.65) * w)
	_a(FOOT_R_Y, 0.03 * _bump(u, 0.25, 0.65) * w)
	_a(HIP_Y, -0.03 * _bump(u, 0.66, 0.94) * w)
	_a(ARM_L_ROLL, 0.9 * _bump(u, 0.15, 0.75) * w)
	_a(ARM_R_ROLL, 0.9 * _bump(u, 0.15, 0.75) * w)


## Gestes des verbes moteurs (perform). Le contact avec l'objet a lieu vers 35–60 % du geste.
func _eval_action(gn: String, u: float, t: float, w: float, pt: Vector3) -> void:
	var e := _env(u, 0.0, 0.3, 0.7, 1.0) * w
	match gn:
		"act_look":
			_a(HIP_PITCH, -0.07 * e)
			_a(EYE_SIZE, 0.1 * e)
			_a(BROW_RAISE, 0.3 * e)
			_a(BROW_ALPHA, 0.3 * e)
		"act_sniff":
			_a(HIP_PITCH, -0.3 * e)
			_a(HIP_Y, -0.025 * e)
			_a(HEAD_PITCH, -0.1 * e + 0.06 * sin(t * TAU * 7.0) * _env(u, 0.3, 0.4, 0.75, 0.85) * w)
			_a(EYE_OPEN, -0.45 * e)
			_a(MOUTH_ROUND, 0.4 * e)
			_a(MOUTH_WIDTH, -0.3 * e)
		"act_touch":
			var s := _env(u, 0.0, 0.35, 0.6, 1.0) * w
			_arms_to(pt, s, 0.0, [1])
			_a(HIP_PITCH, -0.12 * s)
			_a(HIP_Y, -0.01 * s)
			_a(EYE_SIZE, 0.08 * s)
			_a(MOUTH_ROUND, 0.3 * s)
		"act_push":
			_arms_to(pt, e, 0.22)
			_a(HIP_PITCH, -0.3 * e)
			_a(HIP_Z, -0.03 * e)
			_a(FOOT_R_Z, 0.05 * e)
			_a(FOOT_L_Z, -0.03 * e)
			_a(SQUASH, 0.06 * _bump(u, 0.3, 0.6) * w)
			_a(BROW_ANGLE, 0.5 * e)
			_a(BROW_ALPHA, 0.7 * e)
			_a(EYE_OPEN, -0.25 * e)
			_a(MOUTH_WIDTH, -0.3 * e)
		"act_pick_up":
			var s := _env(u, 0.0, 0.35, 0.5, 0.85) * w
			_a(HIP_Y, -0.055 * s)
			_a(HIP_PITCH, -0.3 * s)
			_a(SQUASH, 0.08 * s)
			_arms_to(pt, s, 0.25)
			_a(MOUTH_ROUND, 0.3 * s)
			_a(EYE_SIZE, 0.06 * s)
		"act_drop":
			var s := _env(u, 0.0, 0.35, 0.5, 1.0) * w
			_a(HIP_Y, -0.045 * s)
			_a(HIP_PITCH, -0.22 * s)
			_a(ARM_L_PITCH, -0.35 * s)
			_a(ARM_R_PITCH, -0.35 * s)
		"act_throw":
			var back := _bump(u, 0.0, 0.5) * w
			var fwd := _env(u, 0.42, 0.55, 0.7, 1.0) * w
			_a(HIP_PITCH, 0.18 * back - 0.25 * fwd)
			_a(HIP_YAW, 0.25 * back - 0.2 * fwd)
			for side in 2:
				_to(ARM_L_PITCH + side * 3, 2.6, back)
				_to(ARM_L_PITCH + side * 3, 1.4, fwd)
			_a(SQUASH, 0.06 * back - 0.06 * fwd)
			_a(FOOT_R_Z, 0.05 * (back + fwd))
			_a(BROW_ANGLE, 0.4 * back)
			_a(BROW_ALPHA, 0.5 * back)
			_a(MOUTH_OPEN, 0.4 * fwd)
			_a(MOUTH_ROUND, 0.5 * fwd)
		"act_eat":
			if held_radius >= 0.0:
				for side in 2:
					_to(ARM_L_PITCH + side * 3, 1.75, e)
					_to(ARM_L_YAW + side * 3, 0.6, e)
			else:
				_a(HIP_PITCH, -0.28 * e)
				_a(HIP_Y, -0.02 * e)
			_a(MOUTH_OPEN, 0.85 * _bump(u, 0.15, 0.4) * w)
			var chew := _env(u, 0.42, 0.5, 0.85, 0.95) * w
			_a(MOUTH_OPEN, 0.25 * (0.5 + 0.5 * sin(t * TAU * 4.5)) * chew)
			_a(MOUTH_ROUND, 0.3 * chew)
			_a(EYE_OPEN, -0.4 * chew)
			_a(HEAD_PITCH, 0.04 * sin(t * TAU * 4.5) * chew)
		"act_shake":
			_arms_to(pt, e, 0.2)
			var s := sin(t * TAU * 7.0) * _env(u, 0.2, 0.3, 0.75, 0.85) * w
			_a(HIP_ROLL, 0.08 * s)
			_a(HIP_YAW, 0.1 * s)
			_a(HEAD_ROLL, -0.06 * s)
			_a(BROW_ANGLE, 0.4 * e)
			_a(BROW_ALPHA, 0.6 * e)
			_a(MOUTH_OPEN, 0.3 * e)
			_a(EYE_OPEN, -0.3 * e)
		"act_sit_on":
			_a(HIP_Y, -0.02 * e)
			_arms_to(pt, e, 0.1)
		"act_jump_into":
			_a(SQUASH, (0.18 * _bump(u, 0.0, 0.32) - 0.1 * _bump(u, 0.3, 0.55) + 0.2 * _bump(u, 0.62, 0.9)) * w)
			_a(HIP_Y, -0.04 * _bump(u, 0.0, 0.32) * w)
			_a(ARM_L_ROLL, 1.3 * _bump(u, 0.25, 0.8) * w)
			_a(ARM_R_ROLL, 1.3 * _bump(u, 0.25, 0.8) * w)
			_a(FOOT_L_Y, 0.03 * _bump(u, 0.3, 0.6) * w)
			_a(FOOT_R_Y, 0.03 * _bump(u, 0.3, 0.6) * w)
			_a(MOUTH_OPEN, 0.4 * e)
			_a(EYE_SMILE, 0.6 * _bump(u, 0.55, 1.0) * w)
		"act_fill":
			_a(HIP_Y, -0.06 * e - 0.01 * sin(t * TAU * 1.5) * e)
			_a(HIP_PITCH, -0.35 * e)
			for side in 2:
				_to(ARM_L_PITCH + side * 3, 0.9, e)
				_to(ARM_L_YAW + side * 3, 0.3, e)
			_a(HEAD_PITCH, -0.2 * e)
		"act_pour":
			var tilt := _env(u, 0.3, 0.5, 0.75, 0.9) * w
			held_tilt = 1.1 * tilt
			for side in 2:
				_to(ARM_L_PITCH + side * 3, 1.3 + 0.35 * tilt, e)
				_to(ARM_L_YAW + side * 3, 0.35, e)
			_a(HIP_PITCH, -0.12 * e)
			_a(HEAD_PITCH, -0.12 * e)
			_a(MOUTH_ROUND, 0.3 * e)


# --- Application aux pivots ---------------------------------------------------------------------

func _apply(dt: float) -> void:
	var b := body
	b.base.position = Vector3(out[BASE_X], out[BASE_Y], out[BASE_Z])
	b.base.rotation = Vector3(out[BASE_PITCH], out[BASE_YAW], out[BASE_ROLL])
	b.hips.position = Vector3(out[HIP_X], CreatureBody.HIP_H + out[HIP_Y], out[HIP_Z])
	b.hips.rotation = Vector3(out[HIP_PITCH], out[HIP_YAW], out[HIP_ROLL])
	var s := clampf(out[SQUASH], -0.3, 0.4)
	b.torso.scale = Vector3(1.0 + s * 0.5, 1.0 - s, 1.0 + s * 0.5)
	b.neck.rotation = Vector3(out[HEAD_PITCH], out[HEAD_YAW], out[HEAD_ROLL])
	for side in 2:
		var sx := -1.0 if side == 0 else 1.0
		var a := ARM_L_PITCH + side * 3
		var sh := CreatureBody.SHOULDER
		b.shoulders[side].position = Vector3(sh.x * sx, sh.y + out[SHOULDER_Y], sh.z)
		b.arms[side].rotation = Vector3(out[a], out[a + 1] * sx, out[a + 2] * sx)
		var f := FOOT_L_X + side * 4
		b.feet[side].position = Vector3((CreatureBody.FOOT_W + out[f]) * sx, maxf(out[f + 1], -0.08), CreatureBody.FOOT_Z + out[f + 2])
		b.feet[side].rotation = Vector3(out[f + 3], out[HIP_YAW] * 0.4, 0.0)
	b.update_legs()
	var blink := 0.0
	if _blink_t >= 0.0:
		var q := _blink_t / _blink_len
		blink = smoothstep(0.0, 0.35, q) * (1.0 - smoothstep(0.45, 1.0, q))
	b.set_face({
		"eye_open": clampf(out[EYE_OPEN], 0.0, 1.15) * (1.0 - blink),
		"eye_smile": clampf(out[EYE_SMILE], 0.0, 1.0),
		"eye_size": clampf(out[EYE_SIZE], 0.7, 1.45),
		"gaze": Vector2(clampf(out[GAZE_X], -1.0, 1.0), clampf(out[GAZE_Y], -1.0, 1.0)),
		"brow_alpha": clampf(out[BROW_ALPHA], 0.0, 1.0),
		"brow_angle": clampf(out[BROW_ANGLE], -1.0, 1.0),
		"brow_raise": clampf(out[BROW_RAISE], -0.5, 1.2),
		"mouth_open": clampf(out[MOUTH_OPEN], 0.0, 1.0),
		"mouth_curve": clampf(out[MOUTH_CURVE], -1.0, 1.0),
		"mouth_width": clampf(out[MOUTH_WIDTH], 0.5, 1.4),
		"mouth_round": clampf(out[MOUTH_ROUND], 0.0, 1.0),
		"blush": clampf(out[BLUSH], 0.0, 1.0),
	})
	if absf(wet - _wet_shown) > 0.01:
		_wet_shown = wet
		b.set_wetness(wet)
	if b.is_inside_tree():
		_secondary(dt)


## Mouvements secondaires : la pousse et le pan de l'écharpe suivent l'inertie du corps.
func _secondary(dt: float) -> void:
	var b := body
	var tip := b.sprout.global_position
	var pan := b.scarf_tail[0].global_position
	if not _sec_init:
		_sec_init = true
		_sprout_prev = tip
		_scarf_prev = pan
		return
	var v := (tip - _sprout_prev) / dt
	_sprout_prev = tip
	var acc := ((v - _sprout_vel) / dt).limit_length(40.0)
	_sprout_vel = v
	_sprout_acc = MathX.damp_v3(_sprout_acc, acc, 18.0, dt)
	var la := b.head.global_basis.orthonormalized().inverse() * _sprout_acc
	var droop := -0.45 * _mv("sadness") - 0.5 * (1.0 if pose == "sleep" else 0.0) - 0.25 * _mv("fatigue")
	var sway := 0.05 * sin(_t * 1.7) + 0.03 * sin(_t * 2.9 + 1.0)
	var sp := MathX.spring(_sprout.x, _sprout.y, clampf(-la.z * 0.03, -0.6, 0.6) + droop + sway * 0.4, 2.2, 0.25, dt)
	var sr := MathX.spring(_sprout.z, _sprout.w, clampf(la.x * 0.03, -0.6, 0.6) + sway, 2.2, 0.25, dt)
	_sprout = Vector4(sp.x, sp.y, sr.x, sr.y)
	b.sprout.rotation = Vector3(_sprout.x, 0.0, _sprout.z)
	b.sprout_tip.rotation = Vector3(_sprout.x * 0.7, 0.0, _sprout.z * 0.7)
	# Écharpe : traînée de l'air (vitesse locale) + pesanteur + flottement.
	var pv := (pan - _scarf_prev) / dt
	_scarf_prev = pan
	_scarf_vel = MathX.damp_v3(_scarf_vel, pv.limit_length(6.0), 10.0, dt)
	var tb := b.torso.global_basis.orthonormalized().inverse()
	var lv := tb * _scarf_vel
	var g := tb * Vector3.DOWN
	var rest_p := atan2(-g.z, -g.y)
	var rest_r := asin(clampf(g.x, -1.0, 1.0))
	var spd := Vector2(lv.x, lv.z).length()
	var flutter := sin(_t * 9.0) * 0.1 * minf(spd, 2.0) + 0.05 * sin(_t * 1.3)
	var p0 := clampf(rest_p + lv.z * 0.55 - absf(lv.y) * 0.25, -1.5, 0.6) + flutter
	var r0 := clampf(rest_r - lv.x * 0.5, -1.0, 1.0)
	var s0 := MathX.spring(_scarf[0], _scarf[1], p0, 1.8, 0.3, dt)
	var s1 := MathX.spring(_scarf[2], _scarf[3], r0, 1.8, 0.3, dt)
	var f2 := sin(_t * 9.0 - 1.2) * 0.14 * minf(spd, 2.0)
	var s2 := MathX.spring(_scarf[4], _scarf[5], (p0 - rest_p) * 0.5 + f2, 2.6, 0.35, dt)
	var s3 := MathX.spring(_scarf[6], _scarf[7], (r0 - rest_r) * 0.4, 2.6, 0.35, dt)
	_scarf = PackedFloat32Array([s0.x, s0.y, s1.x, s1.y, s2.x, s2.y, s3.x, s3.y])
	b.scarf_tail[0].rotation = Vector3(_scarf[0], 0.0, _scarf[2])
	b.scarf_tail[1].rotation = Vector3(_scarf[4], 0.0, _scarf[6])


## Aucune valeur non finie (contrôle des tests).
func is_finite_pose() -> bool:
	for i in CH_COUNT:
		if is_nan(out[i]) or is_inf(out[i]):
			return false
	return true
