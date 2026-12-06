class_name CameraRig
extends Node3D
## Caméra à la troisième personne (contrat §4) : orbite autour de Lumi, zoom à la molette,
## suivi amorti, jamais sous le terrain ni derrière un gros obstacle, recentrage lent
## derrière Lumi quand l'utilisateur ne touche à rien. Aucune interface visible.
##
## Entrées lues dans _unhandled_input : l'interface (fenêtre de discussion) consomme d'abord
## les siennes. Souris : clic gauche ou droit maintenu + glisser = orbite, molette = zoom.
## Clavier : flèches = orbite, Page préc./suiv. ou +/- = zoom. Aucune action de l'InputMap.

const DIST_MIN := 2.0
const DIST_MAX := 14.0
const DIST_DEFAULT := 5.5
const PITCH_MIN := deg_to_rad(12.0)
const PITCH_MAX := deg_to_rad(70.0)
const RECENTER_DELAY := 6.0
const FOCUS_HEIGHT := 0.38
const ORBIT_SENS := 0.0065
const KEY_ORBIT := 1.7
const CLEARANCE := 0.35

var camera: Camera3D
var target: Node3D
var world = null                 ## World (non typé, contrat §2)
var yaw := 0.0                   ## azimut : 0 = caméra du côté +Z de la cible
var pitch := deg_to_rad(26.0)
var distance := DIST_DEFAULT     ## distance voulue (zoom)
var follow_rate := 5.0

var _focus := Vector3.ZERO
var _dist_s := DIST_DEFAULT
var _dist_cur := DIST_DEFAULT
var _allowed := DIST_MAX
var _idle := 0.0
var _keys := {}
var _prev_target := Vector3.ZERO
var _target_speed := 0.0
var _ready_once := false


func _init() -> void:
	name = "CameraRig"
	process_priority = 50
	process_physics_priority = 50
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 50.0
	camera.near = 0.05
	camera.far = 160.0
	add_child(camera)


func setup(t: Node3D, w) -> void:
	target = t
	world = w
	yaw = t.global_rotation.y
	snap()


## Place immédiatement la caméra (sans amorti).
func snap() -> void:
	if target == null:
		return
	_focus = target.global_position + Vector3(0, FOCUS_HEIGHT, 0)
	_prev_target = target.global_position
	_dist_s = distance
	_dist_cur = minf(distance, _allowed)
	_ready_once = true
	_place()


func orbit(d_yaw: float, d_pitch: float) -> void:
	yaw = wrapf(yaw + d_yaw, -PI, PI)
	pitch = clampf(pitch + d_pitch, PITCH_MIN, PITCH_MAX)
	_idle = 0.0


func zoom(factor: float) -> void:
	distance = clampf(distance * factor, DIST_MIN, DIST_MAX)
	_idle = 0.0


func set_view(yaw_rad: float, pitch_rad: float, dist: float) -> void:
	yaw = yaw_rad
	pitch = clampf(pitch_rad, PITCH_MIN, PITCH_MAX)
	distance = clampf(dist, DIST_MIN, DIST_MAX)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom(1.0 / 1.12)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom(1.12)
		elif mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_idle = 0.0
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
			orbit(-mm.relative.x * ORBIT_SENS, mm.relative.y * ORBIT_SENS)
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN, KEY_PLUS, KEY_MINUS, KEY_KP_ADD, KEY_KP_SUBTRACT]:
			_keys[k.keycode] = k.pressed
			_idle = 0.0


func _key(code: int) -> bool:
	return bool(_keys.get(code, false)) and Input.is_key_pressed(code)


func _physics_process(_dt: float) -> void:
	if target == null or not is_inside_tree():
		return
	# Distance permise : un gros obstacle (couche 1) entre Lumi et la caméra la rapproche.
	var dir := _dir()
	var from := _focus
	var to := _focus + dir * _dist_s
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	if target is CollisionObject3D:
		q.exclude = [(target as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	_allowed = DIST_MAX
	if not hit.is_empty():
		_allowed = maxf(from.distance_to(hit["position"]) - 0.3, 0.7)


func _process(dt: float) -> void:
	if target == null:
		return
	if not _ready_once:
		snap()
	_idle += dt
	if _key(KEY_LEFT):
		orbit(KEY_ORBIT * dt, 0.0)
	if _key(KEY_RIGHT):
		orbit(-KEY_ORBIT * dt, 0.0)
	if _key(KEY_UP):
		orbit(0.0, KEY_ORBIT * 0.6 * dt)
	if _key(KEY_DOWN):
		orbit(0.0, -KEY_ORBIT * 0.6 * dt)
	if _key(KEY_PAGEUP) or _key(KEY_PLUS) or _key(KEY_KP_ADD):
		zoom(1.0 - 1.2 * dt)
	if _key(KEY_PAGEDOWN) or _key(KEY_MINUS) or _key(KEY_KP_SUBTRACT):
		zoom(1.0 + 1.2 * dt)
	var tp := target.global_position
	var v := MathX.flat(tp - _prev_target).length() / maxf(dt, 1e-3)
	_prev_target = tp
	_target_speed = MathX.damp(_target_speed, v, 4.0, dt)
	_focus = MathX.damp_v3(_focus, tp + Vector3(0, FOCUS_HEIGHT, 0), follow_rate, dt)
	# Recentrage lent derrière Lumi quand il se déplace et que l'utilisateur ne fait rien.
	if _idle > RECENTER_DELAY and _target_speed > 0.25:
		yaw = MathX.damp_angle(yaw, target.global_rotation.y, 0.55, dt)
	_dist_s = MathX.damp(_dist_s, distance, 6.0, dt)
	var want := minf(_dist_s, _allowed)
	_dist_cur = MathX.damp(_dist_cur, want, 14.0 if want < _dist_cur else 2.5, dt)
	_place()


func _dir() -> Vector3:
	return Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))


func _place() -> void:
	var pos := _focus + _dir() * _dist_cur
	var terrain = world.get("terrain") if world != null else null
	if terrain != null:
		# Jamais sous le terrain : on remonte la caméra (et le long du segment de visée).
		var floor_y: float = terrain.height_at(pos.x, pos.z) + CLEARANCE
		for t in [0.35, 0.6, 0.8]:
			var p := _focus.lerp(pos, float(t))
			floor_y = maxf(floor_y, terrain.height_at(p.x, p.z) + CLEARANCE * 0.6 - (p.y - pos.y))
		pos.y = maxf(pos.y, floor_y)
	camera.global_position = pos
	if pos.distance_to(_focus) > 0.01:
		camera.look_at(_focus, Vector3.UP)
	if world != null and world.has_method("set_camera_position"):
		if world.get_method_argument_count("set_camera_position") >= 2:
			world.set_camera_position(pos, _focus)
		else:
			world.set_camera_position(pos)
