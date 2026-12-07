class_name FxLayer
extends Node3D
## Particules dessinées du monde : bouffées, étincelles, feuilles, gouttes, éclaboussures,
## aigrettes de pissenlit.
##
## Une seule MultiMeshInstance3D (≤ 256 instances) dont le tampon est rempli en bloc sur le CPU :
## 12 flottants de transformation + 4 de couleur + 4 de données (rotation, forme, graine,
## retournement) par instance. Le dessin des formes est fait par particle.gdshader.
## Aucun coût quand rien n'est actif : traitement arrêté et visible_instance_count = 0.
## Les particules légères dérivent avec le vent (DayNight.shared_wind, miroir de lumi_wind) et
## s'arrêtent sur le sol (terrain du monde parent s'il existe, sinon hauteur indicative).

enum Shape { PUFF, LEAF, DROP, SEED, STAR, SPLASH }

const MAX := 256
const STRIDE := 20            ## flottants par instance
const SHADER := preload("res://src/render/shaders/particle.gdshader")
const WIND_SPEED := 1.8       ## vitesse de l'air (m/s) pour un vent de 1
const GRAVITY := 9.8

## Comportement par forme : gravité relative, traînée (1/s), sensibilité au vent, voltige (m/s²).
const GRAV := [-0.06, 0.32, 1.0, 0.045, -0.04, 0.0]
const DRAG := [3.2, 2.4, 0.12, 2.6, 2.8, 0.0]
const WIND_K := [0.5, 1.0, 0.04, 1.0, 0.25, 0.0]
const FLUTTER := [0.0, 3.0, 0.0, 0.6, 0.0, 0.0]
## Durées de fondu (s) : apparition, disparition.
const FADE_IN := [0.08, 0.15, 0.02, 0.4, 0.05, 0.02]
const FADE_OUT := [0.7, 0.8, 0.08, 1.2, 0.35, 0.3]

const LEAF_COLORS := [Palette.PEACH, Palette.BUTTER, Color("f5b8a6"), Palette.LEAF, Palette.LEAF_LIGHT, Palette.WOOD_LIGHT]
const STAR_COLORS := [Palette.BUTTER, Palette.WHITE_PETAL, Palette.PINK, Palette.LILAC, Color("fbe7a8")]
const DROP_COLOR := Color("d3ecf0")
const SPLASH_COLOR := Color("dff1f1")
const SEED_COLOR := Color("fffdf6")

var multimesh: MultiMesh
var buffer := PackedFloat32Array()
var terrain: Terrain           ## sol pour arrêter les chutes (trouvé dans le monde parent)
var paused := false            ## fige la simulation (captures) ; le dessin continue

var _mmi: MultiMeshInstance3D
var _count := 0
var _time := 0.0
var _steal := 0
var _frame := 0
var _rng := RandomNumberGenerator.new()

# État des particules (structure de tableaux : rapide en GDScript).
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _shape := PackedInt32Array()
var _landed := PackedByteArray()
var _age := PackedFloat32Array()
var _life := PackedFloat32Array()
var _size0 := PackedFloat32Array()
var _size1 := PackedFloat32Array()
var _rot := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _floor := PackedFloat32Array()
var _grav := PackedFloat32Array()
var _drag := PackedFloat32Array()
var _windk := PackedFloat32Array()


func _init() -> void:
	_rng.seed = 90210
	# Redimensionnement explicite (les tableaux compactés sont copiés à l'écriture).
	_pos.resize(MAX)
	_vel.resize(MAX)
	_shape.resize(MAX)
	_landed.resize(MAX)
	_age.resize(MAX)
	_life.resize(MAX)
	_size0.resize(MAX)
	_size1.resize(MAX)
	_rot.resize(MAX)
	_phase.resize(MAX)
	_floor.resize(MAX)
	_grav.resize(MAX)
	_drag.resize(MAX)
	_windk.resize(MAX)
	buffer.resize(MAX * STRIDE)
	buffer.fill(0.0)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.render_priority = 2
	quad.material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	multimesh.instance_count = MAX
	multimesh.visible_instance_count = 0
	multimesh.custom_aabb = AABB(Vector3(-70.0, -15.0, -70.0), Vector3(140.0, 60.0, 140.0))
	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "Particles"
	_mmi.multimesh = multimesh
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mmi.visible = false
	add_child(_mmi)


func _ready() -> void:
	set_process(_count > 0)


func _process(delta: float) -> void:
	if paused:
		return
	step(delta)


## Nombre de particules vivantes (y compris celles qui attendent leur émission).
func active_count() -> int:
	return _count


func clear() -> void:
	_count = 0
	buffer.fill(0.0)
	_flush()


# --- Émetteurs (API du contrat §2.1) --------------------------------------------------------

## Petites bouffées rondes (poussière, spores, duvet) qui gonflent et s'effacent.
func puff(pos: Vector3, color: Color, count := 8) -> void:
	for k in count:
		var dir := _rand_flat()
		var vel := dir * _rng.randf_range(0.25, 0.75) + Vector3(0.0, _rng.randf_range(0.15, 0.55), 0.0)
		var c := color.lightened(_rng.randf_range(0.0, 0.12))
		var s0 := _rng.randf_range(0.06, 0.11)
		_spawn(Shape.PUFF, pos + dir * 0.04, vel, c, s0, s0 * _rng.randf_range(1.8, 2.6), _rng.randf_range(0.9, 1.6), k * 0.015, pos.y - 0.3)


## Petites étoiles à quatre branches qui jaillissent, flottent et scintillent.
func sparkle(pos: Vector3, count := 8) -> void:
	for k in count:
		var dir := _rand_flat()
		var vel := dir * _rng.randf_range(0.4, 1.1) + Vector3(0.0, _rng.randf_range(0.3, 0.9), 0.0)
		var c: Color = STAR_COLORS[_rng.randi() % STAR_COLORS.size()]
		var s0 := _rng.randf_range(0.07, 0.12)
		_spawn(Shape.STAR, pos, vel, c, s0, s0, _rng.randf_range(0.7, 1.3), _rng.randf() * 0.15, pos.y - 0.4)


## Feuilles soulevées qui retombent en voltigeant.
func leaves(pos: Vector3, count := 10, spread := 1.0) -> void:
	for k in count:
		var dir := _rand_flat()
		var start := pos + dir * _rng.randf_range(0.0, 0.3) * spread
		var vel := dir * _rng.randf_range(0.4, 1.3) * spread + Vector3(0.0, _rng.randf_range(1.2, 2.6) * spread, 0.0)
		var c: Color = LEAF_COLORS[_rng.randi() % LEAF_COLORS.size()]
		var s0 := _rng.randf_range(0.09, 0.14)
		_spawn(Shape.LEAF, start, vel, c, s0, s0, _rng.randf_range(3.0, 5.0), k * 0.02, pos.y - 0.25)


## Filet de gouttes de `from` vers `to` (arrosage), émises en ~0,5 s.
func drops(from: Vector3, to: Vector3, count := 10) -> void:
	var dist := from.distance_to(to)
	var t_fly := clampf(0.3 + dist * 0.22, 0.3, 0.9)
	for k in count:
		var jitter := Vector3(_rng.randf_range(-0.04, 0.04), 0.0, _rng.randf_range(-0.04, 0.04))
		var vel := (to + jitter - from) / t_fly + Vector3(0.0, 0.5 * GRAVITY * t_fly, 0.0)
		var s0 := _rng.randf_range(0.05, 0.075)
		var delay := float(k) / maxf(float(count), 1.0) * 0.5
		_spawn(Shape.DROP, from, vel, DROP_COLOR, s0, s0, t_fly + 0.5, delay, to.y - 0.05)


## Éclaboussure à la surface de l'eau : couronne, gouttes projetées, un peu d'écume.
func splash(pos: Vector3, strength: float) -> void:
	var s := clampf(strength, 0.1, 1.5)
	# Tout retombe à la surface de l'eau (pas au fond) : plancher au moins à pos.y.
	var idx: Array[int] = []
	idx.append(_spawn(Shape.SPLASH, pos, Vector3.ZERO, SPLASH_COLOR, 0.12 + 0.15 * s, 0.25 + 0.45 * s, 0.5, 0.0, pos.y))
	if s > 0.4:
		var off := _rand_flat() * 0.12
		idx.append(_spawn(Shape.SPLASH, pos + off, Vector3.ZERO, SPLASH_COLOR.lightened(0.05), 0.1 + 0.1 * s, 0.18 + 0.3 * s, 0.45, 0.1, pos.y))
	for k in int(4 + 8 * s):
		var dir := _rand_flat()
		var vel := dir * _rng.randf_range(0.5, 1.3) * s + Vector3(0.0, _rng.randf_range(1.5, 3.0) * s, 0.0)
		idx.append(_spawn(Shape.DROP, pos + dir * 0.05, vel, DROP_COLOR, _rng.randf_range(0.04, 0.07), 0.0, 1.4, 0.0, pos.y))
	for k in 2:
		var dir2 := _rand_flat()
		idx.append(_spawn(Shape.PUFF, pos + dir2 * 0.1, dir2 * 0.3 + Vector3(0.0, 0.2, 0.0), Color("f3f8f6"), 0.06, 0.16, 0.6, 0.05, pos.y))
	for i in idx:
		_floor[i] = maxf(_floor[i], pos.y)


## Aigrettes de pissenlit qui s'élèvent et dérivent longtemps avec le vent.
func seeds(pos: Vector3, count := 12) -> void:
	for k in count:
		var dir := _rand_flat()
		var vel := dir * _rng.randf_range(0.2, 0.6) + Vector3(0.0, _rng.randf_range(0.4, 1.0), 0.0)
		var s0 := _rng.randf_range(0.07, 0.1)
		_spawn(Shape.SEED, pos + dir * 0.03, vel, SEED_COLOR, s0, s0, _rng.randf_range(4.5, 7.5), k * 0.03, pos.y - 0.35)


# --- Simulation --------------------------------------------------------------------------------

## Avance la simulation de dt secondes et remplit le tampon de la MultiMesh.
func step(dt: float) -> void:
	_time += dt
	_frame += 1
	if _count == 0:
		return
	var air := _air_velocity()
	var refresh := terrain != null
	var i := 0
	while i < _count:
		var age: float = _age[i] + dt
		var life: float = _life[i]
		if age >= life:
			_kill(i)
			continue
		_age[i] = age
		var o := i * STRIDE
		if age < 0.0:
			# En attente d'émission (filet de gouttes...) : invisible.
			buffer[o] = 0.0
			buffer[o + 5] = 0.0
			buffer[o + 10] = 0.0
			buffer[o + 15] = 0.0
			i += 1
			continue
		var sh: int = _shape[i]
		var p: Vector3 = _pos[i]
		var ph: float = _phase[i]
		var landed: bool = _landed[i] != 0
		var rot: float = _rot[i]
		var flip := 1.0
		if not landed and sh != Shape.SPLASH:
			var v: Vector3 = _vel[i]
			v.y -= GRAVITY * _grav[i] * dt
			v += (air * _windk[i] - v) * minf(_drag[i] * dt, 1.0)
			var fl: float = FLUTTER[sh]
			if fl > 0.0:
				# Voltige : balancement latéral comme une feuille qui plane.
				var sw := sin(age * (3.2 if sh == Shape.LEAF else 1.7) + ph)
				v.x += cos(ph * 2.3) * sw * fl * dt
				v.z += sin(ph * 2.3) * sw * fl * dt
			p += v * dt
			if refresh and (sh == Shape.LEAF or sh == Shape.SEED) and (_frame + i) % 12 == 0:
				_floor[i] = _ground_y(p.x, p.z, _floor[i])
			var fy: float = _floor[i]
			if p.y < fy:
				p.y = fy
				match sh:
					Shape.LEAF, Shape.SEED:
						_landed[i] = 1
						landed = true
						v = Vector3.ZERO
						_rot[i] = _visual_rot(sh, rot, age, ph)
						_life[i] = minf(life, age + 1.6)
						life = _life[i]
					Shape.DROP:
						_life[i] = age
						life = age
					_:
						v.y = absf(v.y) * 0.25
			_vel[i] = v
			_pos[i] = p
		# Apparence : taille, rotation, retournement, opacité.
		var u := age / life
		var s: float = _size0[i]
		var lift := 0.0
		match sh:
			Shape.PUFF:
				s = lerpf(s, _size1[i], 1.0 - (1.0 - u) * (1.0 - u))
			Shape.STAR:
				s *= (0.65 + 0.35 * sin(age * 13.0 + ph)) * minf(age / 0.08, 1.0)
			Shape.SPLASH:
				s = lerpf(s, _size1[i], sqrt(u))
				lift = s * 0.41
			_:
				s *= minf(age / 0.06, 1.0)
		if landed:
			rot = _rot[i]
			flip = 0.6 if sh == Shape.LEAF else 1.0
			lift = s * 0.3
		else:
			rot = _visual_rot(sh, rot, age, ph)
			if sh == Shape.LEAF:
				var c := cos(age * 2.1 + ph * 1.7)
				flip = (1.0 if c >= 0.0 else -1.0) * maxf(absf(c), 0.2)
			elif sh == Shape.SPLASH:
				flip = 1.0 if ph < PI else -1.0
		var alpha := clampf((life - age) / float(FADE_OUT[sh]), 0.0, 1.0) * clampf(age / float(FADE_IN[sh]), 0.0, 1.0)
		if sh == Shape.PUFF:
			# Une bouffée se dissipe tout au long de sa vie.
			alpha = minf(alpha, (1.0 - u) * 1.3)
		buffer[o] = s
		buffer[o + 3] = p.x
		buffer[o + 5] = s
		buffer[o + 7] = p.y + lift
		buffer[o + 10] = s
		buffer[o + 11] = p.z
		buffer[o + 15] = alpha
		buffer[o + 16] = fposmod(rot, TAU)
		buffer[o + 19] = flip
		i += 1
	_flush()


func _visual_rot(sh: int, rot: float, age: float, ph: float) -> float:
	match sh:
		Shape.LEAF:
			return rot + 0.55 * sin(age * 3.2 + ph) + _spin_of(ph) * age * 0.3
		Shape.SEED:
			return 0.22 * sin(age * 1.7 + ph)
		Shape.PUFF, Shape.STAR:
			return rot + _spin_of(ph) * age
	return 0.0


static func _spin_of(ph: float) -> float:
	return (ph / PI - 1.0) * 1.5


func _flush() -> void:
	multimesh.visible_instance_count = _count
	multimesh.buffer = buffer
	var active := _count > 0
	_mmi.visible = active
	if is_inside_tree():
		set_process(active)


func _spawn(shape: int, pos: Vector3, vel: Vector3, color: Color, size0: float, size1: float, life: float, delay: float, floor_hint: float) -> int:
	var i := _count
	if i >= MAX:
		# Plein : on remplace une particule existante.
		_steal = (_steal + 37) % MAX
		i = _steal
	else:
		_count += 1
	_pos[i] = pos
	_vel[i] = vel
	_shape[i] = shape
	_landed[i] = 0
	_age[i] = -delay
	_life[i] = life
	_size0[i] = size0
	_size1[i] = size1
	_phase[i] = _rng.randf() * TAU
	_rot[i] = _rng.randf_range(-0.5, 0.5) if shape != Shape.PUFF and shape != Shape.STAR else _rng.randf() * TAU
	_grav[i] = float(GRAV[shape]) * _rng.randf_range(0.85, 1.15)
	_drag[i] = float(DRAG[shape])
	_windk[i] = float(WIND_K[shape])
	_floor[i] = _ground_y(pos.x, pos.z, floor_hint)
	var o := i * STRIDE
	buffer[o] = 0.0
	buffer[o + 5] = 0.0
	buffer[o + 10] = 0.0
	buffer[o + 12] = color.r
	buffer[o + 13] = color.g
	buffer[o + 14] = color.b
	buffer[o + 15] = 0.0
	buffer[o + 17] = float(shape)
	buffer[o + 18] = _rng.randf()
	if not _mmi.visible or not is_processing():
		_mmi.visible = true
		if is_inside_tree():
			set_process(true)
	return i


## Retire la particule i (échange avec la dernière pour garder un bloc contigu).
func _kill(i: int) -> void:
	var last := _count - 1
	if i != last:
		_pos[i] = _pos[last]
		_vel[i] = _vel[last]
		_shape[i] = _shape[last]
		_landed[i] = _landed[last]
		_age[i] = _age[last]
		_life[i] = _life[last]
		_size0[i] = _size0[last]
		_size1[i] = _size1[last]
		_rot[i] = _rot[last]
		_phase[i] = _phase[last]
		_floor[i] = _floor[last]
		_grav[i] = _grav[last]
		_drag[i] = _drag[last]
		_windk[i] = _windk[last]
		var oi := i * STRIDE
		var ol := last * STRIDE
		for k in STRIDE:
			buffer[oi + k] = buffer[ol + k]
	var oz := last * STRIDE
	buffer[oz] = 0.0
	buffer[oz + 5] = 0.0
	buffer[oz + 10] = 0.0
	buffer[oz + 15] = 0.0
	_count = last


func _air_velocity() -> Vector3:
	var gust := 0.75 + 0.25 * sin(_time * 0.9) * sin(_time * 0.37 + 1.3)
	return DayNight.shared_wind_dir * (DayNight.shared_wind * WIND_SPEED * gust)


## Hauteur du sol (surface de l'eau comprise) ; repli sur `fallback` sans terrain.
func _ground_y(x: float, z: float, fallback: float) -> float:
	if terrain == null:
		var parent := get_parent()
		if parent != null:
			var t = parent.get("terrain")
			if t is Terrain and not (t as Terrain).heights.is_empty():
				terrain = t
	if terrain == null:
		return fallback
	return maxf(terrain.height_at(x, z), WorldLayout.WATER_LEVEL)


func _rand_flat() -> Vector3:
	var a := _rng.randf() * TAU
	return Vector3(cos(a), 0.0, sin(a))
