class_name Creature
extends CharacterBody3D
## Corps de Lumi : déplacements physiques, sauts, prise d'objets, gestes sur les objets.
##
## API publique : contrat §3 (docs/contracts.md). Le monde est utilisé sans le typer (contrat
## §2) : seuls ses membres documentés sont appelés (terrain, rules, footstep, play_sound...).
## Origine du corps au niveau des pieds, avant = -Z local. Couche 4, masque 1 | 2.

signal arrived(ok: bool, reason: String)
signal blocked(pos: Vector3, reason: String)
signal jump_finished(result: Dictionary)
signal stepped(ground: int)
signal fell_in_water()
signal bumped(key: String, impulse: float)
signal _hop_done()

enum Motion { IDLE, PATH, JUMP, SCRIPT }

const LAYER := 4
const MASK := 1 | 2
const RADIUS := 0.15
const HEIGHT := 0.5
const SPEEDS := {"walk": 1.1, "run": 2.4, "sneak": 0.6}
const ACCEL := 5.5
const DECEL := 8.0
const TURN_SPEED := 9.0
const GRAVITY := 9.8
const STEP_HEIGHT := 0.18
const MAX_SLOPE := 0.6981317      ## 40° en radians
const DEEP_WATER := 0.32
const REACH := 0.55
const WET_TIME := 180.0           ## un plongeon sèche en ≈ 3 min
const STUCK_TIME := 2.0
## Saut (formules imposées) : v_h = 0,6 + 2,6·power, v_y = 1,6 + 2,6·lift, g = 9,8.
const JUMP_VH0 := 0.6
const JUMP_VH1 := 2.6
const JUMP_VY0 := 1.6
const JUMP_VY1 := 2.6
const JUMP_CROUCH := 0.15
## Gestes des verbes : [durée, instant du contact] (s).
const ACTIONS := {
	"look": [0.9, 0.35], "sniff": [1.2, 0.55], "touch": [0.9, 0.38], "push": [1.1, 0.42],
	"pick_up": [1.0, 0.45], "drop": [0.8, 0.35], "throw": [1.0, 0.5], "eat": [1.3, 0.45],
	"shake": [1.2, 0.3], "sit_on": [0.8, 0.35], "jump_into": [1.0, 0.25], "fill": [1.4, 0.6],
	"pour": [1.4, 0.6],
}

var world = null                 ## World (non typé, contrat §2)
var terrain: Terrain = null
var body: CreatureBody
var anim: CreatureAnimator
var held: WorldEntity = null
var mood := {"valence": 0.1, "arousal": 0.35, "joy": 0.2, "sadness": 0.0, "surprise": 0.0, "curiosity": 0.3,
	"frustration": 0.0, "calm": 0.4, "excitement": 0.0, "attachment": 0.0, "fatigue": 0.0}
var wet := 0.0
var water_depth := 0.0

var _shape: CollisionShape3D
var _shadow: MeshInstance3D
var _motion := Motion.IDLE
var _path := PackedVector3Array()
var _path_i := 0
var _pace := "walk"
var _stop_dist := 0.3
var _heading := 0.0
var _heading_target := 0.0
var _turn_rate := 0.0
var _hv := Vector3.ZERO
var _prev_hv := Vector3.ZERO
var _acc_s := Vector3.ZERO
var _pose := "stand"
var _pose_lock := 0.0
var _pose_queue: Array = []
var _perched := false
var _acting := false
var _jump := {}
var _script := {}
var _air_t := 0.0
var _safe_point := Vector3.ZERO
var _safe_t := 0.0
var _stuck := false
var _best_d := INF
var _no_progress := 0.0
var _avoid_side := 1.0
var _bump_times := {}
var _held_saved := {}
var _last_reason := "mur"
var _time := 0.0
var _target_speed := 0.0         ## vitesse voulue (m/s) avant le facteur de sol, 0 à l'arrêt


func _init() -> void:
	name = "Lumi"
	collision_layer = LAYER
	collision_mask = MASK
	floor_max_angle = MAX_SLOPE
	floor_snap_length = 0.22
	floor_stop_on_slope = true
	floor_block_on_wall = true
	floor_constant_speed = true
	max_slides = 5
	_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS
	cap.height = HEIGHT
	_shape.shape = cap
	_shape.position = Vector3(0, HEIGHT * 0.5, 0)
	add_child(_shape)
	body = CreatureBody.new()
	add_child(body)
	anim = CreatureAnimator.new()
	anim.body = body
	add_child(anim)
	anim.foot_planted.connect(_on_foot_planted)
	_shadow = MeshInstance3D.new()
	_shadow.name = "Shadow"
	var pm := PlaneMesh.new()
	pm.size = Vector2(0.46, 0.46)
	_shadow.mesh = pm
	_shadow.material_override = Mats.blob_shadow(0.34)
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow.top_level = true
	add_child(_shadow)


func setup(w) -> void:
	world = w
	terrain = w.get("terrain")
	_safe_point = global_position if is_inside_tree() else Vector3.ZERO


func _ready() -> void:
	_heading = rotation.y
	_heading_target = _heading
	_safe_point = global_position


# --- Locomotion (API) --------------------------------------------------------------------------

func follow_path(points: PackedVector3Array, pace := "walk") -> void:
	_cancel_path("interrompu")
	_stuck = false
	_pace = pace if SPEEDS.has(pace) else "walk"
	if points.is_empty():
		call_deferred("emit_signal", "arrived", true, "")
		return
	_path = points
	_path_i = 0
	_stop_dist = 0.3
	_best_d = INF
	_no_progress = 0.0
	_motion = Motion.PATH
	_stand_for_move()


func go_to(target: Vector3, pace := "walk", stop_dist := 0.35) -> void:
	follow_path(PackedVector3Array([target]), pace)
	_stop_dist = maxf(stop_dist, 0.05)


func stop() -> void:
	_cancel_path("interrompu")


## Place Lumi immédiatement (réveil, tests) ; heading en radians (NAN : inchangé).
func teleport(p: Vector3, heading := NAN) -> void:
	_cancel_path("interrompu")
	global_position = p
	velocity = Vector3.ZERO
	_hv = Vector3.ZERO
	_safe_point = p
	if not is_nan(heading):
		_heading = wrapf(heading, -PI, PI)
		_heading_target = _heading
		rotation.y = _heading


func face_toward(p: Vector3) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() > 1e-3:
		_heading_target = atan2(-d.x, -d.z)


func look_at_point(p: Vector3, duration := 1.5) -> void:
	anim.look_at_point(p, duration)


func play_gesture(gesture: String) -> void:
	anim.play_gesture(gesture)


func speak(duration: float) -> void:
	anim.speak(duration)


func set_mouth_level(level: float) -> void:
	anim.set_mouth_level(level)


# --- Saut ----------------------------------------------------------------------------------------

## Vitesses d'impulsion, apogée et portée à plat d'un saut (formules du contrat).
static func predict_jump(power: float, lift: float) -> Dictionary:
	var p := clampf(power, 0.0, 1.0)
	var l := clampf(lift, 0.0, 1.0)
	var vh := JUMP_VH0 + JUMP_VH1 * p
	var vy := JUMP_VY0 + JUMP_VY1 * l
	var t_apex := vy / GRAVITY
	return {"v_h": vh, "v_y": vy, "apex": vy * vy / (2.0 * GRAVITY), "apex_time": t_apex,
		"apex_dist": vh * t_apex, "flight_time": 2.0 * t_apex, "range": vh * 2.0 * t_apex,
		"crouch": JUMP_CROUCH, "gravity": GRAVITY}


## Hauteur de la trajectoire (au-dessus du départ) à la distance horizontale `dist`.
static func jump_height_at(power: float, lift: float, dist: float) -> float:
	var pj := predict_jump(power, lift)
	var t := dist / float(pj["v_h"])
	return float(pj["v_y"]) * t - 0.5 * GRAVITY * t * t


## Distance horizontale où la trajectoire redescend à la hauteur `dh` (−1 si inaccessible).
static func landing_distance(power: float, lift: float, dh: float) -> float:
	var pj := predict_jump(power, lift)
	var vy: float = pj["v_y"]
	var disc := vy * vy - 2.0 * GRAVITY * dh
	if disc < 0.0:
		return -1.0
	return float(pj["v_h"]) * (vy + sqrt(disc)) / GRAVITY


func jump(dir: Vector3, power: float, lift: float) -> void:
	if _motion == Motion.JUMP or _motion == Motion.SCRIPT or _acting or terrain == null:
		var p := global_position
		call_deferred("emit_signal", "jump_finished", {"start": p, "end": p, "landed_on": "ground",
			"height_gain": 0.0, "fell": false, "fail": "occupé"})
		return
	_cancel_path("interrompu")
	var d := Vector3(dir.x, 0.0, dir.z)
	if d.length() < 1e-3:
		d = -global_basis.z
	d = Vector3(d.x, 0.0, d.z).normalized()
	var pj := predict_jump(power, lift)
	var extra := 0.0
	if _pose != "stand":
		extra = 0.3
		_set_pose("stand")
	_jump = {"dir": d, "power": clampf(power, 0.0, 1.0), "lift": clampf(lift, 0.0, 1.0), "vh": pj["v_h"],
		"vy": pj["v_y"], "start": global_position, "t": 0.0, "phase": "crouch", "crouch": JUMP_CROUCH + extra,
		"max_y": global_position.y, "vy_cur": 0.0, "air_t": 0.0}
	_heading_target = atan2(-d.x, -d.z)
	_motion = Motion.JUMP
	_stuck = false
	anim.jump_phase("crouch")


func _phys_jump(dt: float) -> void:
	var j := _jump
	j["t"] = float(j["t"]) + dt
	match str(j["phase"]):
		"crouch":
			_hv = _hv.move_toward(Vector3.ZERO, 14.0 * dt)
			velocity = Vector3(_hv.x, 0.0 if is_on_floor() else velocity.y - GRAVITY * dt, _hv.z)
			move_and_slide()
			_turn(dt, 22.0)
			if float(j["t"]) >= float(j["crouch"]):
				_heading = _heading_target
				rotation.y = _heading
				j["phase"] = "air"
				j["vy_cur"] = j["vy"]
				j["start"] = global_position
				j["max_y"] = global_position.y
				anim.jump_phase("air")
		"air":
			j["air_t"] = float(j["air_t"]) + dt
			var vy: float = j["vy_cur"]
			var dvec: Vector3 = j["dir"]
			# Intégration exacte de la parabole (vitesse moyenne sur le pas).
			velocity = dvec * float(j["vh"]) + Vector3.UP * (vy - 0.5 * GRAVITY * dt)
			move_and_slide()
			vy -= GRAVITY * dt
			if is_on_ceiling() and vy > 0.0:
				vy = 0.0
			j["vy_cur"] = vy
			j["max_y"] = maxf(float(j["max_y"]), global_position.y)
			_hv = Vector3(velocity.x, 0.0, velocity.z)
			if is_on_floor() and vy <= 0.0:
				_land(false)
			elif float(j["air_t"]) > 4.0:
				_land(true)
		"land":
			_hv = _hv.move_toward(Vector3.ZERO, 10.0 * dt)
			velocity = Vector3(_hv.x, 0.0, _hv.z)
			move_and_slide()
			if float(j["t"]) > 0.14:
				_motion = Motion.IDLE


func _land(force_fell: bool) -> void:
	var j := _jump
	var p := global_position
	var start: Vector3 = j["start"]
	var key := _floor_key()
	var landed := "ground"
	if key != "":
		landed = key
	elif water_depth > 0.03:
		landed = "water"
	var res := {"start": start, "end": p, "landed_on": landed, "height_gain": p.y - start.y,
		"fell": force_fell or start.y - p.y > 1.2, "apex": float(j["max_y"]) - start.y,
		"air_time": j["air_t"], "power": j["power"], "lift": j["lift"]}
	j["phase"] = "land"
	j["t"] = 0.0
	_hv *= 0.3
	anim.jump_phase("land")
	_footstep_at(p, 0.6)
	jump_finished.emit(res)


func _floor_key() -> String:
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		if c.get_normal().angle_to(Vector3.UP) <= floor_max_angle + 0.05:
			var k := _key_of(c.get_collider())
			if k != "":
				return k
	return ""


# --- Poses ---------------------------------------------------------------------------------------

func sit_down() -> void:
	_halt()
	_pose_queue.clear()
	_set_pose("sit")


func sit_on(e: WorldEntity) -> void:
	_climb_on(e)


func lie_down() -> void:
	_halt()
	_pose_queue.clear()
	if _pose == "stand":
		_set_pose("sit")
		_pose_queue = [[0.45, "lie"]]
	else:
		_set_pose("lie")


func stand_up() -> void:
	_pose_queue.clear()
	_set_pose("stand")


func sleep() -> void:
	_halt()
	_pose_queue.clear()
	if _pose == "stand":
		_set_pose("sit")
		_pose_queue = [[0.5, "sleep"]]
	else:
		_set_pose("sleep")


func wake_up() -> void:
	if _pose != "sleep":
		return
	_pose_queue.clear()
	_set_pose("sit")
	anim.play_gesture("yawn")
	_pose_queue = [[1.6, "stand"]]


func _set_pose(p: String) -> void:
	if p == _pose:
		return
	var prev := _pose
	_pose = p
	_pose_lock = 0.45 if prev in ["lie", "sleep"] else 0.3
	if p == "stand" and prev == "sit_on" and _perched:
		_perched = false


func _stand_for_move() -> void:
	_pose_queue.clear()
	if _pose != "stand":
		_set_pose("stand")
	else:
		_pose_lock = 0.0


func _halt() -> void:
	_cancel_path("interrompu")


# --- Objets tenus --------------------------------------------------------------------------------

func hold(e: WorldEntity) -> void:
	if e == null or held != null:
		return
	var rb := e.node as RigidBody3D
	if rb == null or not is_instance_valid(rb):
		return
	held = e
	e.state["held"] = true
	_held_saved = {"freeze": rb.freeze, "mode": rb.freeze_mode}
	rb.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	rb.freeze = true
	add_collision_exception_with(rb)
	rb.add_collision_exception_with(self)
	anim.held_radius = e.radius
	_update_held()


func release_held(release_velocity := Vector3.ZERO) -> void:
	if held == null:
		return
	var e := held
	held = null
	anim.held_radius = -1.0
	e.state.erase("held")
	var rb := e.node as RigidBody3D
	if rb == null or not is_instance_valid(rb):
		return
	rb.freeze_mode = _held_saved.get("mode", RigidBody3D.FREEZE_MODE_STATIC)
	rb.freeze = bool(_held_saved.get("freeze", false))
	rb.sleeping = false
	rb.linear_velocity = release_velocity
	rb.angular_velocity = Vector3.ZERO
	# L'exception de collision dure encore un instant : l'objet ne doit pas être expulsé du corps.
	get_tree().create_timer(0.35, false, true).timeout.connect(_restore_collision.bind(rb))


## Paramètre non typé : l'objet peut avoir été libéré (mangé, retiré) avant la fin du délai.
func _restore_collision(rb) -> void:
	if is_instance_valid(rb) and (held == null or held.node != rb):
		remove_collision_exception_with(rb)
		rb.remove_collision_exception_with(self)


func _update_held() -> void:
	if held == null:
		return
	var rb := held.node as RigidBody3D
	if rb == null or not is_instance_valid(rb) or not held.present:
		held = null
		anim.held_radius = -1.0
		return
	var mid := (body.hands[0].global_position + body.hands[1].global_position) * 0.5
	var fwd := -global_basis.z
	fwd = Vector3(fwd.x, 0.0, fwd.z).normalized()
	var p := mid + fwd * held.radius * 0.5 + Vector3(0, held.radius * 0.25, 0)
	var bs := Basis(Vector3.UP, _heading) * Basis(Vector3.RIGHT, -anim.held_tilt)
	rb.global_transform = Transform3D(bs, p)


# --- Gestes sur les objets -----------------------------------------------------------------------

func perform(verb: String, target: WorldEntity, params := {}) -> Dictionary:
	if world == null or world.get("rules") == null:
		return _fail("pas de monde")
	if _acting:
		return _fail("occupé")
	if target == null and verb in ["sniff", "touch", "push", "pick_up", "eat", "shake", "sit_on", "jump_into"]:
		return _fail("pas de cible")
	if target != null:
		if not target.present:
			return _fail("absent")
		if MathX.flat_dist(global_position, target.position()) > REACH + target.radius:
			return _fail("trop loin")
	var spec: Array = ACTIONS.get(verb, [0.9, 0.4])
	var dur := float(spec[0])
	var contact := float(spec[1])
	_acting = true
	_cancel_path("interrompu")
	if _pose in ["lie", "sleep"] or (_pose in ["sit", "sit_on"] and not (verb in ["look", "sniff", "eat", "touch"])):
		_stand_for_move()
		await _wait(_pose_lock)
		_pose_lock = 0.0
	var focus := _action_point(verb, target)
	if target != null:
		face_toward(target.position())
		await _wait_facing(0.5)
	anim.look_at_point(focus, dur + 0.4)
	anim.play_action(verb, dur, focus, params)
	var t0 := _time
	await _wait(contact)
	var res: Dictionary
	match verb:
		"sit_on":
			res = await world.rules.act(verb, self, target, params)
			if str(res.get("fail", "")) == "":
				await _climb_on(target)
		"jump_into":
			var start := global_position
			var dest := target.position()
			dest.y = maxf(terrain.height_at(dest.x, dest.z), dest.y)
			await _hop_to(dest, 0.4, 0.2)
			res = await world.rules.act(verb, self, target, params)
			if str(res.get("fail", "")) != "":
				await _hop_to(start, 0.35, 0.12)
		_:
			res = await world.rules.act(verb, self, target, params)
	var left := dur - (_time - t0) - contact
	if left > 0.0:
		await _wait(left)
	_acting = false
	return res


func _fail(reason: String) -> Dictionary:
	var v := PackedFloat32Array()
	v.resize(WorldRules.FX_COUNT)
	return {"v": v, "events": [], "spawned": [], "fail": reason}


func _action_point(verb: String, e: WorldEntity) -> Vector3:
	if e == null:
		return global_position + (-global_basis.z) * 0.35 + Vector3(0, 0.12, 0)
	var c := e.position()
	var h := clampf(e.top_height, 0.06, 0.5)
	var to_me := MathX.flat(global_position - c)
	to_me = to_me.normalized() if to_me.length() > 1e-3 else Vector3.ZERO
	match verb:
		"pick_up", "jump_into", "fill":
			return c + Vector3(0, 0.03, 0)
		"touch", "push", "shake", "sit_on":
			return c + to_me * e.radius * 0.8 + Vector3(0, minf(h * 0.6, 0.3), 0)
	return c + Vector3(0, h * 0.7, 0)


func _wait(t: float) -> void:
	if t <= 0.0:
		return
	await get_tree().create_timer(t, false, true).timeout


func _wait_facing(max_t: float) -> void:
	var t := 0.0
	while t < max_t and absf(angle_difference(_heading, _heading_target)) > 0.2:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()


## Petit bond scripté (monter sur un objet, sauter dans un tas de feuilles) : coroutine.
func _hop_to(dest: Vector3, dur: float, arc: float) -> void:
	_script = {"kind": "hop", "from": global_position, "to": dest, "t": 0.0, "dur": dur,
		"arc": arc + maxf(0.0, dest.y - global_position.y)}
	_motion = Motion.SCRIPT
	await _hop_done


func _climb_on(e: WorldEntity) -> void:
	if e == null or not e.present or e.top_height > 0.6:
		return
	if MathX.flat_dist(global_position, e.position()) > REACH + e.radius + 0.15:
		return
	_halt()
	var c := e.position()
	var out := MathX.flat(global_position - c)
	out = out.normalized() if out.length() > 1e-3 else Vector3.BACK
	# Assis près du bord, tourné vers l'extérieur : les jambes pendent dans le vide.
	var dest := c + out * clampf(e.radius - 0.07, 0.0, 0.3) + Vector3(0, e.top_height + 0.01, 0)
	await _hop_to(dest, 0.42, 0.12)
	_heading_target = atan2(-out.x, -out.z)
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(dest + Vector3(0, 0.1, 0), dest - Vector3(0, 0.12, 0), 1)
	_perched = space.intersect_ray(q).is_empty()
	_pose_queue.clear()
	_set_pose("sit_on")


# --- Proprioception ------------------------------------------------------------------------------

func get_proprio() -> Dictionary:
	var p := global_position
	return {"pos": p, "vel": velocity, "on_floor": is_on_floor(), "in_water": water_depth > 0.02,
		"water_depth": water_depth, "wet": wet, "ground": _ground_here(), "holding": held.key if held else "",
		"pose": get_pose(), "stuck": _stuck, "target_speed": _target_speed}


## Direction (monde) du regard, orientation de la tête comprise.
func head_direction() -> Vector3:
	if body == null or body.head == null or not body.head.is_inside_tree():
		return Vector3(-sin(_heading), 0.0, -cos(_heading))
	return -body.head.global_basis.z.normalized()


func get_pose() -> String:
	if _acting:
		return "act"
	if _motion == Motion.JUMP or (_motion == Motion.SCRIPT and str(_script.get("kind", "")) == "water"):
		return "jump"
	match _pose:
		"sit", "sit_on":
			return "sit"
		"lie":
			return "lie"
		"sleep":
			return "sleep"
	var spd := Vector2(velocity.x, velocity.z).length()
	if spd > 0.12:
		return "run" if _pace == "run" and spd > 1.5 else "walk"
	return "stand"


func is_acting() -> bool:
	return _acting


func _ground_here() -> int:
	if terrain == null:
		return 0
	var p := global_position
	var g := terrain.ground_at(p.x, p.z)
	if (g == WorldLayout.Ground.SHALLOW or g == WorldLayout.Ground.DEEP) and water_depth <= 0.02:
		return WorldLayout.Ground.ROCK
	return g


# --- Boucle physique -----------------------------------------------------------------------------

func _physics_process(dt: float) -> void:
	if terrain == null:
		return
	_time += dt
	_target_speed = 0.0
	if _pose_lock > 0.0:
		_pose_lock -= dt
	if not _pose_queue.is_empty():
		_pose_queue[0][0] = float(_pose_queue[0][0]) - dt
		if float(_pose_queue[0][0]) <= 0.0:
			var nxt: String = _pose_queue[0][1]
			_pose_queue.pop_front()
			_set_pose(nxt)
	match _motion:
		Motion.JUMP:
			_phys_jump(dt)
		Motion.SCRIPT:
			_phys_script(dt)
		_:
			_phys_ground(dt)
	_update_water(dt)
	_update_held()
	_update_shadow()


func _process(delta: float) -> void:
	if terrain == null:
		return
	var hv := _hv if _motion != Motion.SCRIPT else Vector3.ZERO
	var acc := (hv - _prev_hv) / maxf(delta, 1e-3)
	_prev_hv = hv
	_acc_s = MathX.damp_v3(_acc_s, acc.limit_length(20.0), 10.0, delta)
	anim.speed = Vector2(velocity.x, velocity.z).length() if _motion != Motion.SCRIPT else 0.0
	anim.local_accel = global_basis.orthonormalized().inverse() * _acc_s
	anim.turn_rate = _turn_rate
	anim.pace = _pace
	anim.on_floor = is_on_floor() and _motion != Motion.SCRIPT
	anim.vertical_speed = float(_jump.get("vy_cur", 0.0)) if _motion == Motion.JUMP else velocity.y
	anim.water_depth = water_depth
	anim.pose = _pose
	anim.held_radius = held.radius if held else -1.0
	anim.mood = mood
	anim.wet = wet
	anim.update(delta)


func _phys_ground(dt: float) -> void:
	var desired := Vector3.ZERO
	var was_air := not is_on_floor()
	if _perched and _pose == "sit_on":
		velocity = Vector3.ZERO
		_hv = Vector3.ZERO
		_turn(dt, TURN_SPEED)
		return
	if _motion == Motion.PATH and _pose_lock <= 0.0:
		desired = _path_velocity(dt)
	if desired.length() > 0.05:
		_heading_target = atan2(-desired.x, -desired.z)
	_turn(dt, TURN_SPEED)
	var accel := ACCEL if desired.length_squared() >= _hv.length_squared() else DECEL
	_hv = _hv.move_toward(desired, accel * dt)
	velocity.x = _hv.x
	velocity.z = _hv.z
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * dt
		_air_t += dt
	var pre := _hv
	move_and_slide()
	if desired.length() > 0.05 and is_on_wall():
		_try_step_up(desired.normalized())
	_push_bodies(pre)
	var real := Vector3(velocity.x, 0.0, velocity.z)
	if real.length() < _hv.length():
		_hv = real
	if is_on_floor():
		if was_air and _air_t > 0.18:
			anim.jump_phase("land")
			_footstep_at(global_position, 0.45)
		_air_t = 0.0


func _path_velocity(dt: float) -> Vector3:
	while _path_i < _path.size():
		var target := _path[_path_i]
		var to := MathX.flat(target - global_position)
		var d := to.length()
		var last := _path_i == _path.size() - 1
		if d <= (_stop_dist if last else 0.28):
			if last:
				_end_path(true, "")
				return Vector3.ZERO
			_path_i += 1
			_best_d = INF
			_no_progress = 0.0
			continue
		var dir := to / d
		var hz := _hazard(dir)
		if hz != "":
			_block(hz)
			return Vector3.ZERO
		var steer := _avoid(dir)
		if steer == Vector3.ZERO:
			_block(_last_reason)
			return Vector3.ZERO
		var sp := _speed_here()
		if last:
			sp = minf(sp, 0.3 + (d - _stop_dist) * 2.4)
		var fwd := Vector3(-sin(_heading), 0.0, -cos(_heading))
		sp *= clampf(remap(fwd.dot(steer), -0.3, 0.85, 0.12, 1.0), 0.12, 1.0)
		if d < _best_d - 0.08:
			_best_d = d
			_no_progress = 0.0
		else:
			_no_progress += dt
			if _no_progress > STUCK_TIME:
				_block(_last_reason)
				return Vector3.ZERO
		_target_speed = sp / _ground_k()
		return steer * sp
	return Vector3.ZERO


## Facteur de vitesse du sol sous Lumi (herbe, sable, eau peu profonde…).
func _ground_k() -> float:
	var p := global_position
	var k := terrain.speed_factor_at(p.x, p.z)
	if water_depth <= 0.02 and (k <= 0.4):
		k = 1.0   # sur une pierre ou un objet au-dessus de l'eau
	return maxf(k, 0.2)


func _speed_here() -> float:
	var base: float = SPEEDS.get(_pace, 1.1)
	var m := 1.0 - 0.2 * float(mood.get("sadness", 0.0)) - 0.25 * float(mood.get("fatigue", 0.0)) + 0.1 * float(mood.get("excitement", 0.0))
	if held != null and float(held.prop("mass", 0.2)) > 0.3:
		m *= 0.85
	return base * _ground_k() * clampf(m, 0.6, 1.15)


func _hazard(dir: Vector3) -> String:
	var p := global_position
	var here_depth := terrain.water_depth_at(p.x, p.z)
	var b := _bounds()
	for dist in [0.22, 0.38]:
		var q := p + dir * float(dist)
		if not b.has_point(Vector2(q.x, q.z)):
			return "bord du monde"
		var dq := terrain.water_depth_at(q.x, q.z)
		if dq > DEEP_WATER and dq > here_depth + 0.01 and p.y < WorldLayout.WATER_LEVEL + 0.15:
			return "eau profonde"
	var q2 := p + dir * 0.35
	var slope := atan2(absf(terrain.height_at(q2.x, q2.z) - terrain.height_at(p.x, p.z)), 0.35)
	if slope > MAX_SLOPE:
		return "pente"
	return ""


func _bounds() -> Rect2:
	if world != null and world.has_method("walkable_bounds"):
		return world.walkable_bounds()
	return Rect2(-56.0, -56.0, 112.0, 112.0)


func _avoid(dir: Vector3) -> Vector3:
	if _cast_free(dir):
		return dir
	# La raison d'un blocage est l'obstacle droit devant, pas celui des sondes de contournement.
	var why := _last_reason
	for a in [0.6, 1.1, 1.6]:
		for s in [_avoid_side, -_avoid_side]:
			var d2 := dir.rotated(Vector3.UP, float(a) * float(s))
			if _cast_free(d2) and _hazard(d2) == "":
				_avoid_side = s
				_last_reason = why
				return d2
	_last_reason = why
	return Vector3.ZERO


## Le passage est-il libre devant (obstacles plus hauts qu'une marche, hors terrain) ?
func _cast_free(dir: Vector3) -> bool:
	if not is_inside_tree():
		return true
	var space := get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.13
	cap.height = 0.3
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.transform = Transform3D(Basis(), global_position + Vector3(0, STEP_HEIGHT + 0.02 + 0.15, 0))
	q.motion = dir * 0.4
	q.collision_mask = 1
	var ex: Array[RID] = [get_rid()]
	if terrain and terrain.body:
		ex.append(terrain.body.get_rid())
	q.exclude = ex
	var r := space.cast_motion(q)
	if r.size() >= 1 and r[0] < 0.999:
		var ray := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.3, 0), global_position + Vector3(0, 0.3, 0) + dir * 0.6, 1, ex)
		var hit := space.intersect_ray(ray)
		_last_reason = _reason_of(hit.get("collider")) if not hit.is_empty() else "mur"
		return false
	return true


func _try_step_up(dir: Vector3) -> bool:
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		if c.get_normal().angle_to(Vector3.UP) > floor_max_angle:
			var o := c.get_collider()
			if o is Node and (o as Node).has_meta("ground"):
				return false
	var from := global_transform
	var up := Vector3.UP * (STEP_HEIGHT + 0.01)
	if test_move(from, up):
		return false
	var raised := from.translated(up)
	var motion := dir * 0.1
	if test_move(raised, motion):
		return false
	var moved := raised.translated(motion)
	var col := KinematicCollision3D.new()
	if not test_move(moved, -up - Vector3(0, 0.02, 0), col):
		return false
	if col.get_normal().angle_to(Vector3.UP) > floor_max_angle:
		return false
	var landing := moved.origin + col.get_travel()
	if landing.y - global_position.y < 0.015:
		return false
	global_position = landing
	return true


func _push_bodies(pre_hv: Vector3) -> void:
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		var rb := c.get_collider() as RigidBody3D
		if rb == null or rb.freeze:
			continue
		var n := -c.get_normal()
		n.y = 0.0
		if n.length() < 0.1:
			continue
		n = n.normalized()
		var push := pre_hv.dot(n)
		if push <= 0.05:
			continue
		var id := rb.get_instance_id()
		if _time - float(_bump_times.get(id, -10.0)) < 0.2:
			continue
		_bump_times[id] = _time
		var imp := clampf(push * 0.12, 0.02, 0.35)
		rb.sleeping = false
		rb.apply_central_impulse(n * imp + Vector3.UP * imp * 0.1)
		var k := _key_of(rb)
		if k != "":
			bumped.emit(k, imp)
		_last_reason = "objet"


func _turn(dt: float, rate: float) -> void:
	var prev := _heading
	var diff := angle_difference(_heading, _heading_target)
	var step := clampf(diff * (1.0 - exp(-10.0 * dt)), -rate * dt, rate * dt)
	_heading = wrapf(_heading + step, -PI, PI)
	rotation.y = _heading
	_turn_rate = angle_difference(prev, _heading) / maxf(dt, 1e-4)


func _cancel_path(reason: String) -> void:
	if _motion == Motion.PATH:
		_motion = Motion.IDLE
		_path = PackedVector3Array()
		arrived.emit(false, reason)


func _end_path(ok: bool, reason: String) -> void:
	_motion = Motion.IDLE
	_path = PackedVector3Array()
	arrived.emit(ok, reason)


func _block(reason: String) -> void:
	_stuck = true
	_motion = Motion.IDLE
	_path = PackedVector3Array()
	var p := global_position
	blocked.emit(p, reason)
	arrived.emit(false, reason)


func _key_of(o: Object) -> String:
	if o == null:
		return ""
	var n := o as Node
	var guard := 0
	while n != null and guard < 4:
		if n.has_meta("entity_key"):
			return str(n.get_meta("entity_key"))
		n = n.get_parent()
		guard += 1
	return ""


func _reason_of(o: Object) -> String:
	if o is Node and (o as Node).has_meta("ground"):
		return "pente"
	if _key_of(o) != "":
		return "objet"
	return "mur"


# --- Mouvements scriptés : petits bonds, chute dans l'eau ----------------------------------------

func _phys_script(dt: float) -> void:
	var s := _script
	s["t"] = float(s["t"]) + dt
	var t: float = s["t"]
	velocity = Vector3.ZERO
	_hv = Vector3.ZERO
	match str(s.get("kind", "")):
		"hop":
			var u := clampf(t / float(s["dur"]), 0.0, 1.0)
			var a: Vector3 = s["from"]
			var b: Vector3 = s["to"]
			var p := a.lerp(b, u)
			p.y += float(s["arc"]) * 4.0 * u * (1.0 - u)
			global_position = p
			if u >= 1.0:
				_motion = Motion.IDLE
				_footstep_at(b, 0.4)
				_hop_done.emit()
		"water":
			var base: Vector3 = s["pos"]
			global_position = base + Vector3(0, 0.025 * sin(t * 6.0), 0)
			if t > 1.3:
				_wcall("puff", [global_position + Vector3(0, 0.25, 0), Color("e8f4f4"), 10])
				global_position = _safe_point + Vector3(0, 0.03, 0)
				_wcall("puff", [_safe_point + Vector3(0, 0.2, 0), Color("fdfaf2"), 8])
				_motion = Motion.IDLE
				_set_pose("stand")
				anim.play_gesture("shiver")
		_:
			_motion = Motion.IDLE


func _update_water(dt: float) -> void:
	var p := global_position
	var td := terrain.water_depth_at(p.x, p.z)
	water_depth = clampf(WorldLayout.WATER_LEVEL - p.y, 0.0, td) if td > 0.0 else 0.0
	if water_depth > 0.05:
		wet = maxf(wet, minf(0.6, water_depth / DEEP_WATER * 0.6))
	else:
		wet = maxf(0.0, wet - dt / WET_TIME)
	if _motion != Motion.SCRIPT and td > DEEP_WATER and p.y < WorldLayout.WATER_LEVEL - 0.12:
		_fall_in_water()
		return
	_safe_t += dt
	if _safe_t > 0.25 and is_on_floor() and water_depth < 0.05 and (_motion == Motion.IDLE or _motion == Motion.PATH):
		_safe_t = 0.0
		_safe_point = p


func _fall_in_water() -> void:
	var p := global_position
	if _motion == Motion.JUMP:
		var j := _jump
		var start: Vector3 = j["start"]
		_motion = Motion.SCRIPT
		jump_finished.emit({"start": start, "end": p, "landed_on": "water", "height_gain": p.y - start.y,
			"fell": true, "apex": float(j["max_y"]) - start.y, "air_time": j["air_t"], "power": j["power"], "lift": j["lift"]})
	elif _motion == Motion.PATH:
		_block("eau profonde")
	_motion = Motion.SCRIPT
	_script = {"kind": "water", "t": 0.0, "pos": Vector3(p.x, WorldLayout.WATER_LEVEL - 0.3, p.z)}
	velocity = Vector3.ZERO
	_hv = Vector3.ZERO
	if held != null:
		release_held(Vector3.ZERO)
	wet = 1.0
	var surf := Vector3(p.x, WorldLayout.WATER_LEVEL, p.z)
	_wcall("add_ripple", [p.x, p.z, 1.0])
	_wcall("play_sound", ["splash", surf, 0.8])
	var fx = world.get("fx") if world != null else null
	if fx != null and fx.has_method("splash"):
		fx.splash(surf, 1.0)
	Events.splash.emit(surf, 1.0)
	anim.play_gesture("surprise")
	fell_in_water.emit()


# --- Pas, ombre, outils --------------------------------------------------------------------------

func _on_foot_planted(_side: int, pos: Vector3) -> void:
	var loud: float = {"sneak": 0.15, "walk": 0.38, "run": 0.65}.get(_pace, 0.38)
	if _pose != "stand" or not is_on_floor():
		return
	_footstep_at(pos, loud)


func _footstep_at(pos: Vector3, loudness: float) -> void:
	if world == null:
		return
	var g := _ground_here()
	var k := _floor_key()
	if k != "" and world.has_method("entity_by_key"):
		var e = world.entity_by_key(k)
		if e != null:
			g = WorldLayout.Ground.ROCK if str(e.kind).contains("stone") or str(e.kind).contains("rock") or e.kind == "boulder" else WorldLayout.Ground.WOOD
	if water_depth > 0.02:
		g = WorldLayout.Ground.SHALLOW
		_wcall("add_ripple", [pos.x, pos.z, 0.35])
	_wcall("footstep", [pos, g, loudness])
	stepped.emit(g)


func _wcall(method: String, args: Array) -> void:
	if world != null and world.has_method(method):
		world.callv(method, args)


func _update_shadow() -> void:
	if not is_inside_tree():
		return
	var p := global_position
	var space := get_world_3d().direct_space_state
	var ex: Array[RID] = [get_rid()]
	if held != null and is_instance_valid(held.node):
		ex.append((held.node as CollisionObject3D).get_rid())
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.25, 0), p - Vector3(0, 4.0, 0), 1 | 2, ex)
	var hit := space.intersect_ray(q)
	var gy := terrain.height_at(p.x, p.z)
	var n := terrain.normal_at(p.x, p.z)
	if not hit.is_empty():
		gy = (hit["position"] as Vector3).y
		n = hit["normal"]
	if terrain.water_depth_at(p.x, p.z) > 0.0 and gy < WorldLayout.WATER_LEVEL:
		gy = WorldLayout.WATER_LEVEL
		n = Vector3.UP
	var h := clampf(p.y - gy, 0.0, 3.0)
	var k := clampf(1.0 - h * 0.35, 0.45, 1.0)
	var lying := 1.0 if _pose in ["lie", "sleep"] else 0.0
	var x_axis := n.cross(global_basis.z).normalized()
	if x_axis.length_squared() < 0.5:
		x_axis = Vector3.RIGHT
	var z_axis := x_axis.cross(n).normalized()
	var bs := Basis(x_axis * k * (1.0 + 0.25 * lying), n, z_axis * k * (1.0 + 0.6 * lying))
	_shadow.global_transform = Transform3D(bs, Vector3(p.x, gy + 0.012, p.z) + z_axis * 0.08 * lying)
