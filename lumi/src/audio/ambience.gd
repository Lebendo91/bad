class_name Ambience
extends Node3D
## Fond sonore du monde, doux et discret : vent (selon sa force), ruisseau (source qui suit le
## point du ruisseau le plus proche de l'auditeur), grillons la nuit, gazouillis d'oiseaux le
## jour depuis des arbres proches, coassements des grenouilles au crépuscule et la nuit.
##
## Les sons viennent de la banque du monde (world.sounds), générée en tâche de fond : rien ne
## démarre avant qu'elle soit prête.

const TREE_KINDS := ["tree", "pine", "birch", "apple_tree", "cherry_tree", "big_tree"]
const BUS := "Ambience"
const BUS_KEYS := {"Ambience": "ambience_db", "SFX": "sfx_db", "Voice": "voice_db"}

var world                       ## World (non typé)
var listener: Node3D
var started := false

var _wind: AudioStreamPlayer
var _crickets: AudioStreamPlayer
var _brook: AudioStreamPlayer3D
var _voices: Array[AudioStreamPlayer3D] = []
var _voice_i := 0
var _rng := RandomNumberGenerator.new()
var _acc := 0.0
var _bird_t := 5.0
var _croak_t := 6.0
var _repeat_left := 0
var _repeat_t := 0.0
var _repeat_voice: AudioStreamPlayer3D
var _brook_target := Vector3.ZERO
var _wind_db := -40.0
var _crickets_db := -60.0


## Crée au besoin les bus « Ambience », « SFX », « Voice » (envoyés vers Master) et règle les
## volumes depuis la section « audio » des réglages. Idempotent.
static func ensure_buses() -> void:
	for bus_name in BUS_KEYS:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx == -1:
			AudioServer.add_bus()
			idx = AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")
		AudioServer.set_bus_volume_db(idx, float(Config.get_value("audio", BUS_KEYS[bus_name])))
	AudioServer.set_bus_volume_db(0, float(Config.get_value("audio", "master_db")))


func setup(w) -> void:
	world = w
	ensure_buses()
	_rng.seed = 5150
	_wind = AudioStreamPlayer.new()
	_wind.name = "Wind"
	_crickets = AudioStreamPlayer.new()
	_crickets.name = "Crickets"
	for p in [_wind, _crickets]:
		p.bus = BUS
		p.volume_db = -60.0
		add_child(p)
	_brook = _player3d("Brook", 4.0, 40.0)
	_brook.volume_db = -7.0
	for k in 3:
		_voices.append(_player3d("Voice%d" % k, 5.0, 45.0))
	set_process(true)


func set_listener(n: Node3D) -> void:
	listener = n


func _process(delta: float) -> void:
	if world == null:
		return
	if not started:
		if not _sounds_ready():
			return
		_start()
	var lp := _listener_pos()
	_acc += delta
	if _acc >= 0.25:
		_acc = 0.0
		_update_levels(lp)
	var k := 1.0 - exp(-2.0 * delta)
	_wind.volume_db = lerpf(_wind.volume_db, _wind_db, k)
	_crickets.volume_db = lerpf(_crickets.volume_db, _crickets_db, k)
	if _brook.is_inside_tree():
		_brook.global_position = _brook.global_position.lerp(_brook_target, 1.0 - exp(-2.5 * delta))
	var night := _night()
	if night < 0.55:
		_bird_t -= delta
		if _bird_t <= 0.0:
			_bird_t = _rng.randf_range(4.0, 15.0)
			_chirp(lp)
	var croak_level := clampf(night * 1.2 + _dusk() * 0.9, 0.0, 1.0)
	if croak_level > 0.3:
		_croak_t -= delta
		if _croak_t <= 0.0:
			_croak_t = _rng.randf_range(5.0, 16.0) / croak_level
			_croak(lp)
	if _repeat_left > 0:
		_repeat_t -= delta
		if _repeat_t <= 0.0 and _repeat_voice:
			_repeat_left -= 1
			_repeat_t = _rng.randf_range(0.45, 0.7)
			_repeat_voice.pitch_scale *= _rng.randf_range(0.97, 1.03)
			_repeat_voice.play()


func _sounds_ready() -> bool:
	var s = world.get("sounds")
	if s == null:
		return false
	if not s.ready and s.has_method("poll"):
		s.poll()
	return s.ready


func _start() -> void:
	started = true
	var s = world.get("sounds")
	_wind.stream = s.get_sound("wind")
	_brook.stream = s.get_sound("brook")
	_crickets.stream = s.get_sound("crickets")
	_update_levels(_listener_pos())
	if _brook.is_inside_tree():
		_brook.global_position = _brook_target
	if _wind.stream:
		_wind.play()
	if _brook.stream:
		_brook.play()


func _update_levels(lp: Vector3) -> void:
	var dn = world.get("day_night")
	var wind: float = float(dn.wind) if dn != null and dn.get("wind") != null else DayNight.shared_wind
	_wind_db = linear_to_db(0.1 + 0.5 * wind) - 6.0
	var night := _night()
	if night > 0.08:
		_crickets_db = linear_to_db(maxf(0.45 * pow(night, 1.5), 0.001)) - 6.0
		if not _crickets.playing and _crickets.stream:
			_crickets.volume_db = -50.0
			_crickets.play()
	else:
		_crickets_db = -60.0
		if _crickets.playing and _crickets.volume_db < -45.0:
			_crickets.stop()
	# Ruisseau : la source suit le point du lit le plus proche de l'auditeur.
	var q := nearest_stream_point(Vector2(lp.x, lp.z))
	var terrain = world.get("terrain")
	var y := 0.15
	if terrain != null:
		y = maxf(terrain.height_at(q.x, q.y), WorldLayout.WATER_LEVEL) + 0.15
	_brook_target = Vector3(q.x, y, q.y)
	var far := Vector2(lp.x, lp.z).distance_to(q) > 45.0
	if _brook.playing or _brook.stream_paused:
		_brook.stream_paused = far


## Point du ruisseau (WorldLayout.STREAM) le plus proche de p (plan horizontal).
static func nearest_stream_point(p: Vector2) -> Vector2:
	var best := INF
	var bp := WorldLayout.STREAM[0]
	for i in WorldLayout.STREAM.size() - 1:
		var a: Vector2 = WorldLayout.STREAM[i]
		var ab: Vector2 = WorldLayout.STREAM[i + 1] - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var q := a + ab * t
		var d := p.distance_to(q)
		if d < best:
			best = d
			bp = q
	return bp


func _chirp(lp: Vector3) -> void:
	var trees: Array = []
	for e in world.entities_near(lp, 24.0):
		if e.kind in TREE_KINDS:
			trees.append(e)
	if trees.is_empty():
		return
	var e: WorldEntity = trees[_rng.randi() % trees.size()]
	var v := _next_voice()
	v.stream = world.sounds.get_sound("chirp")
	v.global_position = e.top_point() - Vector3(0.0, 0.6, 0.0)
	v.volume_db = _rng.randf_range(-17.0, -11.0)
	v.pitch_scale = _rng.randf_range(0.92, 1.12)
	v.play()


func _croak(lp: Vector3) -> void:
	var frogs: Array = []
	for e in world.entities_near(lp, 40.0):
		if e.kind == "frog":
			frogs.append(e)
	if frogs.is_empty():
		return
	var e: WorldEntity = frogs[_rng.randi() % frogs.size()]
	var v := _next_voice()
	v.stream = world.sounds.get_sound("croak")
	v.global_position = e.position() + Vector3(0.0, 0.08, 0.0)
	v.volume_db = _rng.randf_range(-13.0, -8.0)
	v.pitch_scale = _rng.randf_range(0.9, 1.1)
	v.play()
	_repeat_voice = v
	_repeat_left = _rng.randi_range(0, 2)
	_repeat_t = _rng.randf_range(0.45, 0.7)


func _night() -> float:
	if world.has_method("night"):
		return float(world.night())
	return 0.0


func _dusk() -> float:
	var dn = world.get("day_night")
	if dn != null and dn.get("dusk") != null:
		return float(dn.dusk)
	return 0.0


func _listener_pos() -> Vector3:
	if listener != null and is_instance_valid(listener) and listener.is_inside_tree():
		return listener.global_position
	if is_inside_tree():
		var cam := get_viewport().get_camera_3d()
		if cam:
			return cam.global_position
	return Vector3.ZERO


func _next_voice() -> AudioStreamPlayer3D:
	_voice_i = (_voice_i + 1) % _voices.size()
	return _voices[_voice_i]


func _player3d(n: String, unit: float, max_dist: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.name = n
	p.bus = BUS
	p.unit_size = unit
	p.max_distance = max_dist
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	add_child(p)
	return p
