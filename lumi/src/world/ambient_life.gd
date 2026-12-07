class_name AmbientLife
extends Node3D
## Petite vie du monde : grenouilles au bord de l'étang et papillons de la prairie et du jardin
## (entités vivantes et farouches), lucioles la nuit (simple décor lumineux).
##
## Grenouilles et papillons sont des WorldEntity enregistrées auprès du monde : Lumi peut les
## percevoir, les approcher, les toucher… et les voir fuir. Placement et clés déterministes
## (graine fixe). Dépendances au monde : terrain, register_entity, entities_near, play_sound,
## add_ripple, night() (et fx s'il existe, pour les éclaboussures).

const FROG_COUNT := 2
const BUTTERFLY_COUNT := 5
const FIREFLY_COUNT := 24
const FLOWER_KINDS := ["daisy", "poppy", "bluebell", "tulip", "sunflower", "lavender", "dandelion"]
const WING_COLORS := [Palette.LILAC, Palette.BUTTER, Palette.PINK, Palette.LILAC, Palette.BUTTER]
const FROG_GREEN := Palette.MINT
const FROG_BELLY := Color("f8eedb")
const FIREFLY_COLOR := Color(0.86, 0.96, 0.58)
const SWIM_Y := -0.03            ## hauteur d'une grenouille qui nage (surface de l'eau = 0)


class Frog:
	var e: WorldEntity
	var node: Node3D
	var body: Node3D             ## pivot aux pattes (écrasement / étirement)
	var throat: Node3D
	var shadow: Node3D
	var state := "sit"           ## sit, crouch, hop, land, swim
	var after_land := "sit"
	var timer := 8.0             ## avant le prochain saut
	var turn_t := 3.0
	var pos := Vector3.ZERO
	var home := Vector3.ZERO
	var yaw := 0.0
	var yaw_goal := 0.0
	var hop_from := Vector3.ZERO
	var hop_to := Vector3.ZERO
	var hop_t := 0.0
	var hop_dur := 0.45
	var hop_h := 0.2
	var hop_water := false
	var crouch := 0.0
	var land := 0.0
	var swim_to := Vector3.INF
	var ripple_t := 0.0
	var breathe := 0.0
	var fleeing := false
	var squash := Vector3.ONE


class Butterfly:
	var e: WorldEntity
	var node: Node3D
	var wing_l: Node3D
	var wing_r: Node3D
	var shadow: Node3D
	var state := "fly"           ## fly, to_flower, rest, flee, sleep
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var heading := 0.0
	var speed := 0.7
	var vy := 0.0
	var home := Vector2.ZERO
	var home_r := 8.0
	var alt := 1.0
	var boost_t := 0.0           ## vol plus haut après une frayeur
	var flap := 0.0
	var timer := 6.0
	var target := Vector3.ZERO
	var flee_t := 0.0
	var seed := 0


var world                        ## World (non typé)
var frogs: Array[WorldEntity] = []
var butterflies: Array[WorldEntity] = []

var _frogs: Array[Frog] = []
var _flies: Array[Butterfly] = []
var _by_key := {}
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _check_t := 0.0
var _night_t := 0.0
var _night := 0.0
var _seen := {}                  ## créature -> dernière position (vitesse d'approche)
var _terrain: Terrain
var _ff_mmi: MultiMeshInstance3D
var _ff_mm: MultiMesh
var _ff_anchor := PackedVector3Array()
var _ff_phase := PackedFloat32Array()
var _ff_period := PackedFloat32Array()
var _ff_buf := PackedFloat32Array()

static var _mesh_cache := {}


func setup(w, quality: Dictionary) -> void:
	world = w
	_terrain = w.get("terrain")
	_rng.seed = 7131
	var placed: Array[Vector3] = []
	for i in FROG_COUNT:
		var p := _frog_spot(placed)
		placed.append(p)
		_add_frog(i, p)
	for i in BUTTERFLY_COUNT:
		_add_butterfly(i)
	var n := clampi(int(round(FIREFLY_COUNT * float(quality.get("ambient_life", 1.0)))), 6, FIREFLY_COUNT)
	_build_fireflies(n)
	_update_night()


## Fuite (coroutine, ≈ 0,8 s) : la grenouille bondit loin de from_pos (vers l'eau de
## préférence) ; le papillon s'envole plus haut et plus loin.
func flee(e: WorldEntity, from_pos: Vector3) -> void:
	var d = _by_key.get(e.key if e else "")
	if d == null:
		return
	if d is Frog:
		_frog_start_flee(d, from_pos)
	else:
		_fly_start_flee(d, from_pos)
	if not is_inside_tree():
		_finish_now(d)
		return
	var waited := 0.0
	while _is_fleeing(d) and waited < 2.0:
		await get_tree().process_frame
		waited += maxf(get_process_delta_time(), 1.0 / 120.0)


func to_save() -> Dictionary:
	var fr := []
	for f in _frogs:
		fr.append({"key": f.e.key, "pos": [f.pos.x, f.pos.y, f.pos.z], "yaw": f.yaw, "home": [f.home.x, f.home.y, f.home.z]})
	var bf := []
	for b in _flies:
		bf.append({"key": b.e.key, "pos": [b.pos.x, b.pos.y, b.pos.z], "heading": b.heading})
	return {"frogs": fr, "butterflies": bf}


func from_save(d: Dictionary) -> void:
	for item in d.get("frogs", []):
		if not (item is Dictionary):
			continue
		var f = _by_key.get(str(item.get("key", "")))
		var p = _vec3(item.get("pos"))
		if f is Frog and p != null:
			f.pos = p
			var h = _vec3(item.get("home"))
			if h != null:
				f.home = h
			f.yaw = float(item.get("yaw", 0.0))
			f.yaw_goal = f.yaw
			f.fleeing = false
			f.state = "swim" if _is_pond_water(p.x, p.z) else "sit"
			if f.state == "swim":
				f.pos.y = SWIM_Y
			f.swim_to = Vector3.INF
			_apply_frog(f)
	for item in d.get("butterflies", []):
		if not (item is Dictionary):
			continue
		var b = _by_key.get(str(item.get("key", "")))
		var p = _vec3(item.get("pos"))
		if b is Butterfly and p != null:
			b.pos = p
			b.heading = float(item.get("heading", 0.0))
			if b.state != "sleep":
				b.state = "fly"
	_update_night()


func _process(delta: float) -> void:
	_t += delta
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = 0.15
		_check_creatures(0.15)
	_night_t -= delta
	if _night_t <= 0.0:
		_night_t = 1.0
		_update_night()
	for f in _frogs:
		_update_frog(f, delta)
	for b in _flies:
		if b.state != "sleep":
			_update_butterfly(b, delta)
	_update_fireflies()


# --- Grenouilles -----------------------------------------------------------------------------

func _frog_spot(taken: Array[Vector3]) -> Vector3:
	var fallback := Vector3(WorldLayout.POND.x - WorldLayout.POND_RADII.x * 1.05, 0.2, WorldLayout.POND.y)
	for k in 400:
		var a := _rng.randf() * TAU
		var s := _rng.randf_range(0.95, 1.2)
		var x := WorldLayout.POND.x + cos(a) * WorldLayout.POND_RADII.x * s
		var z := WorldLayout.POND.y + sin(a) * WorldLayout.POND_RADII.y * s
		if not _is_shore(x, z):
			continue
		var ok := true
		for q in taken:
			if Vector2(q.x - x, q.z - z).length() < 5.0:
				ok = false
		if ok:
			return Vector3(x, _ground_y(x, z), z)
	return fallback


func _add_frog(i: int, p: Vector3) -> void:
	var f := Frog.new()
	var e := WorldEntity.new()
	e.key = "frog_%d" % i
	e.kind = "frog"
	e.props = {"alive": true, "skittish": true, "rigid": 0.3, "resonance": 0.0, "edible": 0.0, "taste": -0.5, "buoyancy": 1.0}
	e.look = EntityFactory._look(FROG_GREEN, FROG_BELLY, 0.12, 0.8, 0.3, 0.35, 0.0, 0.45, 0.0, 0.0)
	e.radius = 0.12
	e.top_height = 0.12
	e.home_position = p
	var meshes := _frog_meshes()
	var node := Node3D.new()
	node.name = e.key
	var body := Node3D.new()
	body.name = "Body"
	node.add_child(body)
	_mesh(body, meshes[0], Mats.toon(0.8), "Skin")
	_mesh(body, meshes[1], Mats.toon(0.0), "Details")
	var throat := Node3D.new()
	throat.name = "Throat"
	throat.position = Vector3(0.0, 0.036, -0.075)
	body.add_child(throat)
	_mesh(throat, meshes[2], Mats.toon(0.6), "Mesh")
	e.node = node
	f.e = e
	f.node = node
	f.body = body
	f.throat = throat
	f.shadow = _make_shadow(Vector2(0.2, 0.16), 0.3)
	f.pos = p
	f.home = p
	f.yaw = atan2(-(WorldLayout.POND.x - p.x), -(WorldLayout.POND.y - p.z))
	f.yaw_goal = f.yaw
	f.timer = _rng.randf_range(4.0, 14.0)
	f.breathe = _rng.randf() * 3.0
	add_child(node)
	_apply_frog(f)
	_register(e)
	_frogs.append(f)
	frogs.append(e)
	_by_key[e.key] = f


func _update_frog(f: Frog, dt: float) -> void:
	f.breathe += dt
	var b := 0.5 + 0.5 * sin(f.breathe * TAU * 0.8)
	var g := b * b * b
	f.throat.scale = Vector3(1.0 + 0.35 * g, 1.0 + 0.5 * g, 1.0 + 0.3 * g)
	var sq := Vector3(1.0 + 0.015 * b, 1.0 - 0.012 * b, 1.0)
	match f.state:
		"sit":
			f.timer -= dt
			f.turn_t -= dt
			if f.turn_t <= 0.0:
				f.turn_t = _rng.randf_range(3.0, 9.0)
				f.yaw_goal = f.yaw + _rng.randf_range(-0.8, 0.8)
			if f.timer <= 0.0:
				_frog_next_hop(f)
		"crouch":
			f.crouch -= dt
			sq = Vector3(1.08, 0.82, 1.05)
			if f.crouch <= 0.0:
				f.state = "hop"
				f.hop_t = 0.0
		"hop":
			f.hop_t += dt
			var u := clampf(f.hop_t / f.hop_dur, 0.0, 1.0)
			f.pos = f.hop_from.lerp(f.hop_to, u) + Vector3(0.0, 4.0 * f.hop_h * u * (1.0 - u), 0.0)
			sq = Vector3(0.92, 1.0 + 0.1 * sin(PI * u), 1.16)
			if u >= 1.0:
				_frog_landed(f)
		"land":
			f.land -= dt
			sq = Vector3(1.1, 0.86, 1.0)
			if f.land <= 0.0:
				f.state = f.after_land
				f.fleeing = false
		"swim":
			_frog_swim(f, dt)
			sq = Vector3(1.0, 1.0, 1.0 + 0.05 * sin(_t * 6.0))
	f.yaw = MathX.damp_angle(f.yaw, f.yaw_goal, 6.0, dt)
	f.squash = MathX.damp_v3(f.squash, sq, 18.0, dt)
	_apply_frog(f)


func _apply_frog(f: Frog) -> void:
	_place(f.node, f.pos)
	f.node.rotation = Vector3(0.0, f.yaw, 0.0)
	f.body.scale = f.squash
	var swimming := f.state == "swim" or (f.state == "land" and f.after_land == "swim")
	f.shadow.visible = not swimming
	if not swimming:
		var gy := _ground_y(f.pos.x, f.pos.z)
		var k := clampf(1.0 - (f.pos.y - gy) * 1.5, 0.4, 1.0)
		_place(f.shadow, Vector3(f.pos.x, gy + 0.012, f.pos.z))
		f.shadow.scale = Vector3(k, 1.0, k)


func _frog_next_hop(f: Frog) -> void:
	f.timer = _rng.randf_range(6.0, 25.0)
	var target := Vector3.INF
	var water := false
	if _rng.randf() < 0.22:
		target = _water_point_near(f.pos, 0.6, 1.6)
		water = target != Vector3.INF
	if target == Vector3.INF:
		target = _shore_point_near(f.pos, 0.5, 1.6, f.home)
	if target == Vector3.INF:
		f.yaw_goal = f.yaw + _rng.randf_range(-1.0, 1.0)
		return
	_frog_start_hop(f, target, 0.42, 0.16 + f.pos.distance_to(target) * 0.08, 0.12)
	f.hop_water = water


func _frog_start_hop(f: Frog, target: Vector3, dur: float, height: float, crouch: float) -> void:
	f.hop_from = f.pos
	f.hop_to = target
	f.hop_dur = dur
	f.hop_h = height
	f.hop_water = _is_pond_water(target.x, target.z)
	f.crouch = crouch
	f.state = "crouch" if crouch > 0.0 else "hop"
	f.hop_t = 0.0
	var d := MathX.flat(target - f.pos)
	if d.length() > 0.01:
		f.yaw_goal = atan2(-d.x, -d.z)
		f.yaw = f.yaw_goal


func _frog_landed(f: Frog) -> void:
	f.pos = f.hop_to
	if f.hop_water:
		f.pos.y = SWIM_Y
		world.play_sound("plop", f.pos, 0.35)
		world.add_ripple(f.pos.x, f.pos.z, 0.7)
		var fx = world.get("fx")
		if fx != null and fx.has_method("splash"):
			fx.splash(Vector3(f.pos.x, WorldLayout.WATER_LEVEL, f.pos.z), 0.35)
		f.after_land = "swim"
		f.swim_to = Vector3.INF
	else:
		f.after_land = "sit"
	f.state = "land"
	f.land = 0.1


func _frog_swim(f: Frog, dt: float) -> void:
	if f.swim_to == Vector3.INF:
		f.swim_to = _shore_point_near(f.pos, 0.8, 4.0, f.home)
		if f.swim_to == Vector3.INF:
			f.swim_to = _shore_point_near(f.pos, 0.8, 9.0, f.home)
		if f.swim_to == Vector3.INF:
			f.swim_to = f.home
	var to := MathX.flat(f.swim_to - f.pos)
	var dist := to.length()
	if dist < 0.45:
		_frog_start_hop(f, f.swim_to, 0.35, 0.12, 0.05)
		return
	f.yaw_goal = atan2(-to.x, -to.z)
	f.pos += to / dist * 0.22 * dt
	f.pos.y = SWIM_Y + 0.008 * sin(_t * 3.0 + float(f.e.key.length()))
	f.ripple_t -= dt
	if f.ripple_t <= 0.0:
		f.ripple_t = 1.4
		world.add_ripple(f.pos.x, f.pos.z, 0.18)


func _frog_start_flee(f: Frog, from_pos: Vector3) -> void:
	var away := MathX.flat(f.pos - from_pos)
	if away.length() < 0.05:
		away = Vector3(-sin(f.yaw), 0.0, -cos(f.yaw))
	away = away.normalized()
	var best := Vector3.INF
	var water := false
	for k in 14:
		var dir := away.rotated(Vector3.UP, _rng.randf_range(-1.0, 1.0))
		var dist := _rng.randf_range(1.5, 2.5)
		var x := f.pos.x + dir.x * dist
		var z := f.pos.z + dir.z * dist
		if absf(x) > WorldLayout.HALF - 8.0 or absf(z) > WorldLayout.HALF - 8.0:
			continue
		if _is_pond_water(x, z):
			best = Vector3(x, SWIM_Y, z)
			water = true
			break
		if best == Vector3.INF:
			best = Vector3(x, _ground_y(x, z), z)
	if best == Vector3.INF:
		best = f.pos + away * 1.8
		best.y = _ground_y(best.x, best.z)
	f.fleeing = true
	f.pos.y = maxf(f.pos.y, SWIM_Y)
	_frog_start_hop(f, best, 0.62, 0.42, 0.08)
	f.hop_water = water
	f.timer = _rng.randf_range(6.0, 25.0)


func _is_shore(x: float, z: float) -> bool:
	var pn := WorldLayout.pond_norm(Vector2(x, z))
	if pn < 0.93 or pn > 1.2 or _terrain == null:
		return false
	var g := _terrain.ground_at(x, z)
	return g == WorldLayout.Ground.SAND or g == WorldLayout.Ground.MUD


func _is_pond_water(x: float, z: float) -> bool:
	return _terrain != null and _terrain.is_water(x, z) and WorldLayout.pond_norm(Vector2(x, z)) < 1.05


func _shore_point_near(from: Vector3, dmin: float, dmax: float, home: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_score := INF
	for k in 16:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(dmin, dmax)
		var x := from.x + cos(a) * r
		var z := from.z + sin(a) * r
		if not _is_shore(x, z):
			continue
		var score := Vector2(x - home.x, z - home.z).length()
		if score < best_score:
			best_score = score
			best = Vector3(x, _ground_y(x, z), z)
	return best


func _water_point_near(from: Vector3, dmin: float, dmax: float) -> Vector3:
	for k in 10:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(dmin, dmax)
		var x := from.x + cos(a) * r
		var z := from.z + sin(a) * r
		if _is_pond_water(x, z) and _terrain.water_depth_at(x, z) > 0.05:
			return Vector3(x, SWIM_Y, z)
	return Vector3.INF


# --- Papillons -------------------------------------------------------------------------------

func _add_butterfly(i: int) -> void:
	var b := Butterfly.new()
	var e := WorldEntity.new()
	var col: Color = WING_COLORS[i % WING_COLORS.size()]
	e.key = "butterfly_%d" % i
	e.kind = "butterfly"
	e.props = {"alive": true, "skittish": true, "flying": true, "rigid": 0.05, "resonance": 0.0, "edible": 0.0, "taste": -0.3, "buoyancy": 0.9}
	e.look = EntityFactory._look(col, Palette.INK, 0.07, 0.35, 0.3, 0.9, 0.25, 0.15, 0.0, 0.0)
	e.radius = 0.07
	e.top_height = 0.03
	var meshes := _butterfly_meshes(col)
	var node := Node3D.new()
	node.name = e.key
	_mesh(node, meshes[0], Mats.toon(0.5), "Body")
	var wr := Node3D.new()
	wr.name = "WingR"
	wr.position = Vector3(0.004, 0.003, 0.0)
	node.add_child(wr)
	_mesh(wr, meshes[1], Mats.toon(0.5), "Mesh")
	var wl := Node3D.new()
	wl.name = "WingL"
	wl.position = Vector3(-0.004, 0.003, 0.0)
	node.add_child(wl)
	_mesh(wl, meshes[2], Mats.toon(0.5), "Mesh")
	e.node = node
	b.e = e
	b.node = node
	b.wing_r = wr
	b.wing_l = wl
	b.shadow = _make_shadow(Vector2(0.11, 0.08), 0.2)
	b.seed = i * 7 + 3
	if i < 3:
		b.home = WorldLayout.MEADOW
		b.home_r = 9.0
	else:
		b.home = WorldLayout.GARDEN.get_center()
		b.home_r = 6.5
	var a := _rng.randf() * TAU
	var r := _rng.randf() * b.home_r * 0.6
	var x := b.home.x + cos(a) * r
	var z := b.home.y + sin(a) * r
	b.alt = _rng.randf_range(0.7, 1.3)
	b.pos = Vector3(x, _ground_y(x, z) + b.alt, z)
	b.heading = _rng.randf() * TAU
	b.speed = _rng.randf_range(0.6, 0.9)
	b.timer = _rng.randf_range(3.0, 10.0)
	b.flap = _rng.randf() * TAU
	e.home_position = b.pos
	add_child(node)
	_place(node, b.pos)
	_register(e)
	_flies.append(b)
	butterflies.append(e)
	_by_key[e.key] = b


func _update_butterfly(b: Butterfly, dt: float) -> void:
	var resting := b.state == "rest"
	b.flap += dt * (TAU * 0.55 if resting else TAU * 3.4)
	b.boost_t = maxf(0.0, b.boost_t - dt)
	match b.state:
		"fly":
			_fly_wander(b, dt)
			b.timer -= dt
			if b.timer <= 0.0:
				b.timer = _rng.randf_range(6.0, 14.0)
				_fly_find_flower(b)
		"to_flower":
			var to := b.target - b.pos
			var dist := to.length()
			if dist < 0.05:
				b.pos = b.target
				b.state = "rest"
				b.timer = _rng.randf_range(3.0, 8.0)
			else:
				b.pos += to / dist * clampf(dist * 1.3, 0.12, b.speed) * dt
				b.heading = lerp_angle(b.heading, atan2(to.z, to.x), minf(1.0, dt * 4.0))
		"rest":
			b.timer -= dt
			if b.timer <= 0.0:
				b.state = "fly"
				b.vy = 0.5
				b.timer = _rng.randf_range(6.0, 14.0)
		"flee":
			b.flee_t -= dt
			b.pos += b.vel * dt
			b.vel *= exp(-1.2 * dt)
			if b.flee_t <= 0.0:
				b.state = "fly"
				b.vy = 0.0
				b.timer = _rng.randf_range(4.0, 8.0)
	# Ailes : battement en vol, ouverture lente au repos.
	var ang := deg_to_rad(64.0 + 20.0 * sin(b.flap)) if resting else deg_to_rad(12.0 + 58.0 * (0.5 + 0.5 * sin(b.flap)))
	b.wing_r.rotation = Vector3(0.0, 0.0, ang)
	b.wing_l.rotation = Vector3(0.0, 0.0, -ang)
	var bob := 0.0 if resting else 0.018 * sin(b.flap + 1.2)
	_place(b.node, b.pos + Vector3(0.0, bob, 0.0))
	b.node.rotation = Vector3(0.0, atan2(-cos(b.heading), -sin(b.heading)), 0.0)
	var gy := _ground_y(b.pos.x, b.pos.z)
	_place(b.shadow, Vector3(b.pos.x, gy + 0.012, b.pos.z))
	var k := clampf(1.2 - (b.pos.y - gy) * 0.35, 0.35, 1.0)
	b.shadow.scale = Vector3(k, 1.0, k)


func _fly_wander(b: Butterfly, dt: float) -> void:
	var n := MathX.value_noise(_t * 0.45 + b.seed * 3.1, b.seed * 1.7, 300 + b.seed) - 0.5
	b.heading += n * 3.2 * dt
	var to_home := b.home - Vector2(b.pos.x, b.pos.z)
	var dh := to_home.length()
	if dh > b.home_r:
		b.heading = lerp_angle(b.heading, atan2(to_home.y, to_home.x), minf(1.0, dt * 0.9 * (dh - b.home_r + 1.0)))
	var sp := b.speed * (0.8 + 0.4 * MathX.value_noise(_t * 0.3, float(b.seed), 77))
	b.pos += Vector3(cos(b.heading), 0.0, sin(b.heading)) * sp * dt
	var alt := b.alt + (1.0 if b.boost_t > 0.0 else 0.0)
	var target_y := _ground_y(b.pos.x, b.pos.z) + alt + 0.25 * sin(_t * 0.8 + b.seed)
	b.vy = MathX.damp(b.vy, (target_y - b.pos.y) * 1.5, 3.0, dt)
	b.pos.y += b.vy * dt


func _fly_find_flower(b: Butterfly) -> void:
	var cands: Array = []
	for e in world.entities_near(b.pos, 5.0):
		if e.kind in FLOWER_KINDS and e.present and float(e.state.get("bloom", 1.0)) > 0.4:
			cands.append(e)
	if cands.is_empty():
		return
	var f: WorldEntity = cands[_rng.randi() % cands.size()]
	b.target = f.top_point() + Vector3(0.0, 0.03, 0.0)
	b.state = "to_flower"


func _fly_start_flee(b: Butterfly, from_pos: Vector3) -> void:
	if b.state == "sleep":
		return
	var away := MathX.flat(b.pos - from_pos)
	if away.length() < 0.05:
		away = Vector3(cos(b.heading), 0.0, sin(b.heading))
	away = away.normalized()
	b.heading = atan2(away.z, away.x)
	b.vel = away * 2.4 + Vector3(0.0, 1.6, 0.0)
	b.state = "flee"
	b.flee_t = 0.8
	b.boost_t = 6.0


func _sleep(b: Butterfly) -> void:
	b.state = "sleep"
	b.e.present = false
	b.node.visible = false
	b.shadow.visible = false


func _wake(b: Butterfly) -> void:
	var a := _rng.randf() * TAU
	var r := _rng.randf() * b.home_r * 0.6
	var x := b.home.x + cos(a) * r
	var z := b.home.y + sin(a) * r
	b.pos = Vector3(x, _ground_y(x, z) + b.alt, z)
	b.state = "fly"
	b.e.present = true
	b.node.visible = true
	b.shadow.visible = true
	_place(b.node, b.pos)


# --- Fuite, nuit, créatures --------------------------------------------------------------------

func _is_fleeing(d) -> bool:
	if d is Frog:
		return d.fleeing
	return d.state == "flee"


func _finish_now(d) -> void:
	if d is Frog:
		d.pos = d.hop_to
		d.state = "swim" if d.hop_water else "sit"
		d.fleeing = false
		_apply_frog(d)
	else:
		d.pos += d.vel * 0.6
		d.state = "fly"
		_place(d.node, d.pos)


func _check_creatures(dt: float) -> void:
	if not is_inside_tree():
		return
	var nodes := get_tree().get_nodes_in_group("creature")
	if nodes.is_empty():
		_seen.clear()
		return
	for n in nodes:
		var c := n as Node3D
		if c == null:
			continue
		var p := c.global_position
		var id := c.get_instance_id()
		var prev = _seen.get(id)
		_seen[id] = p
		var vel: Vector3 = (p - prev) / dt if prev != null else Vector3.ZERO
		for f in _frogs:
			if f.fleeing or f.state == "hop" or f.state == "crouch":
				continue
			var to_f := MathX.flat(f.pos - p)
			var dist := to_f.length()
			# Farouche : fuit si une créature arrive vite tout près.
			if dist < 0.9 and vel.dot(to_f / maxf(dist, 0.01)) > 0.9:
				_frog_start_flee(f, p)
		for b in _flies:
			if b.state == "sleep" or b.state == "flee":
				continue
			if b.pos.distance_to(p + Vector3(0.0, 0.3, 0.0)) < 1.1:
				_fly_start_flee(b, p)


func _update_night() -> void:
	if world == null:
		return
	_night = float(world.night()) if world.has_method("night") else 0.0
	for b in _flies:
		if b.state != "sleep" and _night > 0.62:
			_sleep(b)
		elif b.state == "sleep" and _night < 0.45:
			_wake(b)


# --- Lucioles -------------------------------------------------------------------------------

func _build_fireflies(n: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i in n:
		var x := 0.0
		var z := 0.0
		var r := float(i) / float(n)
		if r < 0.4:
			# Rives de l'étang.
			var a := rng.randf() * TAU
			var s := rng.randf_range(1.0, 1.35)
			x = WorldLayout.POND.x + cos(a) * WorldLayout.POND_RADII.x * s
			z = WorldLayout.POND.y + sin(a) * WorldLayout.POND_RADII.y * s
		elif r < 0.7:
			# Lisière du bois, côté prairie.
			var a2 := rng.randf_range(-1.1, 1.1)
			var d := rng.randf_range(17.0, 23.0)
			x = WorldLayout.WOODS.x + cos(a2) * d
			z = WorldLayout.WOODS.y + sin(a2) * d
		else:
			# Autour du nid.
			var a3 := rng.randf() * TAU
			var d3 := rng.randf_range(2.5, 6.0)
			x = WorldLayout.HOME.x + cos(a3) * d3
			z = WorldLayout.HOME.y + sin(a3) * d3
		_ff_anchor.append(Vector3(x, _ground_y(x, z) + rng.randf_range(0.4, 1.2), z))
		_ff_phase.append(rng.randf())
		_ff_period.append(rng.randf_range(2.0, 5.0))
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_ff_mm = MultiMesh.new()
	_ff_mm.transform_format = MultiMesh.TRANSFORM_3D
	_ff_mm.use_colors = true
	_ff_mm.mesh = quad
	_ff_mm.instance_count = n
	_ff_mm.visible_instance_count = 0
	_ff_mm.custom_aabb = AABB(Vector3(-70.0, -10.0, -70.0), Vector3(140.0, 40.0, 140.0))
	_ff_buf.resize(n * 16)
	_ff_buf.fill(0.0)
	_ff_mmi = MultiMeshInstance3D.new()
	_ff_mmi.name = "Fireflies"
	_ff_mmi.multimesh = _ff_mm
	_ff_mmi.material_override = Mats.glow_sprite(FIREFLY_COLOR, 1.2, true)
	_ff_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ff_mmi.visible = false
	add_child(_ff_mmi)


func _update_fireflies() -> void:
	if _ff_mm == null:
		return
	var vis := smoothstep(0.3, 0.55, _night)
	if vis <= 0.001:
		if _ff_mmi.visible:
			_ff_mmi.visible = false
			_ff_mm.visible_instance_count = 0
		return
	var n := _ff_anchor.size()
	for i in n:
		var a := _ff_anchor[i]
		var ph := _ff_phase[i] * TAU
		var p := a + Vector3(sin(_t * 0.31 + ph) * 0.9 + sin(_t * 0.83 + ph * 2.0) * 0.25, sin(_t * 0.53 + ph * 1.3) * 0.35, cos(_t * 0.27 + ph * 0.7) * 0.9)
		var cyc := fposmod(_t / _ff_period[i] + _ff_phase[i], 1.0)
		var blink := smoothstep(0.0, 0.08, cyc) * (1.0 - smoothstep(0.12, 0.38, cyc))
		var o := i * 16
		_ff_buf[o] = 0.15
		_ff_buf[o + 3] = p.x
		_ff_buf[o + 5] = 0.15
		_ff_buf[o + 7] = p.y
		_ff_buf[o + 10] = 0.15
		_ff_buf[o + 11] = p.z
		_ff_buf[o + 12] = 1.0
		_ff_buf[o + 13] = 1.0
		_ff_buf[o + 14] = 1.0
		_ff_buf[o + 15] = (0.15 + 0.85 * blink) * vis
	_ff_mm.visible_instance_count = n
	_ff_mm.buffer = _ff_buf
	_ff_mmi.visible = true


# --- Utilitaires -------------------------------------------------------------------------------

func _register(e: WorldEntity) -> void:
	if world != null and world.has_method("register_entity"):
		world.register_entity(e)


func _place(n: Node3D, p: Vector3) -> void:
	if n.is_inside_tree():
		n.global_position = p
	else:
		n.position = p


func _ground_y(x: float, z: float) -> float:
	if _terrain == null:
		return 0.0
	return maxf(_terrain.height_at(x, z), WorldLayout.WATER_LEVEL)


func _make_shadow(size: Vector2, strength: float) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = size
	q.orientation = PlaneMesh.FACE_Y
	var mi := MeshInstance3D.new()
	mi.name = "Shadow"
	mi.mesh = q
	mi.material_override = Mats.blob_shadow(strength)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


static func _mesh(parent: Node3D, mesh: Mesh, mat: Material, name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _vec3(v) -> Variant:
	if v is Array and v.size() == 3:
		var p := Vector3(float(v[0]), float(v[1]), float(v[2]))
		if p.is_finite() and absf(p.x) < WorldLayout.HALF and absf(p.z) < WorldLayout.HALF:
			return p
	return null


# --- Maillages procéduraux (MeshKit, faces vers -Z) ---------------------------------------------

## Grenouille : [peau avec contour, détails sans contour (yeux, bouche, joues), gorge].
static func _frog_meshes() -> Array:
	if _mesh_cache.has("frog"):
		return _mesh_cache["frog"]
	var green := FROG_GREEN
	var deep := FROG_GREEN.darkened(0.1)
	var skin := MeshKit.new()
	skin.add_blob(MeshKit.xf(Vector3(0.0, 0.058, 0.01)), Vector3(0.072, 0.05, 0.082), 2, deep, green.lightened(0.05))
	skin.add_blob(MeshKit.xf(Vector3(0.0, 0.066, -0.045)), Vector3(0.064, 0.044, 0.056), 2, deep, green.lightened(0.06))
	skin.add_blob(MeshKit.xf(Vector3(0.0, 0.04, -0.03)), Vector3(0.054, 0.034, 0.06), 1, FROG_BELLY, FROG_BELLY)
	for sx in [-1.0, 1.0]:
		skin.add_blob(MeshKit.xf(Vector3(0.038 * sx, 0.103, -0.058)), Vector3(0.026, 0.024, 0.024), 2, green, green.lightened(0.08))
		skin.add_blob(MeshKit.xf(Vector3(0.06 * sx, 0.03, 0.04), Vector3(0.0, 0.0, -20.0 * sx)), Vector3(0.03, 0.026, 0.046), 1, deep, green)
		skin.add_blob(MeshKit.xf(Vector3(0.072 * sx, 0.007, -0.002), Vector3(0.0, 25.0 * sx, 0.0)), Vector3(0.03, 0.007, 0.022), 1, deep, green)
		var arm := MeshKit.bezier(Vector3(0.04 * sx, 0.045, -0.068), Vector3(0.05 * sx, 0.025, -0.08), Vector3(0.047 * sx, 0.006, -0.09), 3)
		skin.add_tube(Transform3D.IDENTITY, arm, MeshKit.radii_taper(arm.size(), 0.01, 0.008), 5, deep, green, false, false)
		skin.add_blob(MeshKit.xf(Vector3(0.05 * sx, 0.005, -0.098)), Vector3(0.016, 0.005, 0.013), 1, deep, green)
	var det := MeshKit.new()
	for sx in [-1.0, 1.0]:
		var eye := Vector3(0.038 * sx, 0.103, -0.058)
		var front := Vector3(0.3 * sx, 0.25, -1.0).normalized()
		det.add_blob(MeshKit.xf(eye + front * 0.021), Vector3(0.013, 0.015, 0.006), 1, Palette.INK_DARK, Palette.INK_DARK)
		det.add_blob(MeshKit.xf(eye + front * 0.025 + Vector3(0.004, 0.007, 0.0)), Vector3(0.0045, 0.0045, 0.002), 0, Color.WHITE, Color.WHITE)
		det.add_blob(MeshKit.xf(Vector3(0.05 * sx, 0.066, -0.093)), Vector3(0.012, 0.007, 0.004), 1, Palette.PINK, Palette.PINK)
	var smile := PackedVector3Array()
	for k in 7:
		var x := lerpf(-0.026, 0.026, float(k) / 6.0)
		smile.append(Vector3(x, 0.06 + 9.0 * x * x, -0.1 + absf(x) * 0.35))
	det.add_tube(Transform3D.IDENTITY, smile, MeshKit.radii_taper(smile.size(), 0.0022, 0.0022), 4, Palette.INK, Palette.INK, true, true)
	for s in [Vector3(0.02, 0.104, 0.022), Vector3(-0.026, 0.099, 0.036), Vector3(0.004, 0.092, 0.06)]:
		det.add_blob(MeshKit.xf(s), Vector3(0.011, 0.004, 0.011), 1, deep.darkened(0.05), deep)
	var throat := MeshKit.new()
	throat.add_blob(Transform3D.IDENTITY, Vector3(0.034, 0.022, 0.03), 2, FROG_BELLY, FROG_BELLY.lightened(0.05))
	var res := [skin.commit(), det.commit(), throat.commit()]
	_mesh_cache["frog"] = res
	return res


## Papillon : [corps et antennes, aile droite (+X), aile gauche (-X)].
static func _butterfly_meshes(col: Color) -> Array:
	var key := "butterfly_" + col.to_html()
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var body := MeshKit.new()
	var dark := Palette.INK.lightened(0.15)
	var spine := PackedVector3Array([Vector3(0.0, 0.0, 0.026), Vector3(0.0, 0.001, 0.0), Vector3(0.0, 0.002, -0.02)])
	body.add_tube(Transform3D.IDENTITY, spine, MeshKit.radii_taper(3, 0.0045, 0.0055), 5, dark, dark.lightened(0.1), true, false)
	body.add_blob(MeshKit.xf(Vector3(0.0, 0.003, -0.026)), Vector3(0.0065, 0.0065, 0.0065), 1, dark, dark)
	for sx in [-1.0, 1.0]:
		var ant := MeshKit.bezier(Vector3(0.002 * sx, 0.006, -0.03), Vector3(0.006 * sx, 0.02, -0.04), Vector3(0.013 * sx, 0.024, -0.052), 3)
		body.add_tube(Transform3D.IDENTITY, ant, MeshKit.radii_taper(ant.size(), 0.0011, 0.0011), 3, dark, dark, false, false)
		body.add_blob(MeshKit.xf(Vector3(0.013 * sx, 0.024, -0.052)), Vector3(0.0028, 0.0028, 0.0028), 0, dark, dark)
	var res := [body.commit(), _wing(1.0, col).commit(), _wing(-1.0, col).commit()]
	_mesh_cache[key] = res
	return res


## Aile construite en miroir par les positions et les angles (pas d'échelle négative,
## qui retournerait les faces).
static func _wing(side: float, col: Color) -> MeshKit:
	var m := MeshKit.new()
	var lo := col.darkened(0.06)
	var hi := col.lightened(0.08)
	m.add_blob(MeshKit.xf(Vector3(0.03 * side, 0.0, -0.01), Vector3(0.0, 15.0 * side, 0.0)), Vector3(0.033, 0.0025, 0.026), 2, lo, hi)
	m.add_blob(MeshKit.xf(Vector3(0.023 * side, 0.0, 0.017), Vector3(0.0, -22.0 * side, 0.0)), Vector3(0.023, 0.0025, 0.018), 1, lo, hi)
	m.add_blob(MeshKit.xf(Vector3(0.037 * side, 0.0026, -0.012)), Vector3(0.008, 0.0012, 0.007), 1, Palette.PAPER_LIGHT, Palette.PAPER_LIGHT)
	m.add_blob(MeshKit.xf(Vector3(0.027 * side, 0.0026, 0.02)), Vector3(0.005, 0.0012, 0.0045), 0, Palette.INK.lightened(0.2), Palette.INK.lightened(0.2))
	return m
