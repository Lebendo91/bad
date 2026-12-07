class_name World
extends Node3D
## Le monde de Lumi : terrain, objets, eau, végétation, sons et vie du monde.
##
## Contrat : docs/contracts.md §2 et §2.1. Le placement est déterministe (graine fixe) : les
## mêmes clés d'objets (« <sorte>_<n> », n à partir de 1) existent à chaque lancement. Les
## objets apparus pendant la vie (pomme tombée...) portent la clé « <sorte>_c<n> ».
## Les sous-systèmes (particules, vie ambiante, jour/nuit, ambiance sonore) sont chargés par
## chemin s'ils existent : chaque fonction de ce fichier fonctionne aussi en leur absence.

signal entity_splashed(key: String)
signal entity_spawned(key: String)
signal entity_removed(key: String)

const SAVE_VERSION := 1
const UPDATE_PERIOD := 30.0          ## repousse du monde : toutes les 30 s de temps du monde
const HOUR := 3600.0
const DAY := 86400.0
const CELL := 8.0                    ## cellules de l'index spatial des objets statiques
const MAX_RADIUS := 3.0              ## plus grand rayon d'objet (marge de l'index)
const WALL := 56.0                   ## murs invisibles à |x| = 56 et |z| = 56
const SFX_POOL := 10
const MAX_SHADOWS := 96
const SMALL_RANGE := 40.0            ## portée de visibilité des petits objets
const MEDIUM_RANGE := 70.0           ## portée des objets moyens (arbres : sans limite)
const STREAM_SPEED := 0.5            ## courant du ruisseau (m/s)
const POND_DRIFT := 0.06             ## dérive lente dans l'étang (m/s)

const FX_PATH := "res://src/world/fx_layer.gd"
const AMBIENT_PATH := "res://src/world/ambient_life.gd"
const DAY_NIGHT_PATH := "res://src/world/day_night.gd"
const AMBIENCE_PATH := "res://src/audio/ambience.gd"
const SOUND_BANK_PATH := "res://src/audio/sound_bank.gd"
const SYNTH_PATH := "res://src/audio/synth.gd"

const TREE_KINDS := ["tree", "pine", "birch", "big_tree", "apple_tree", "cherry_tree"]
const FLOWER_KINDS := ["daisy", "poppy", "bluebell", "tulip", "sunflower", "lavender", "dandelion"]
const STEP_SOUNDS := ["step_grass", "step_grass", "step_path", "step_sand", "step_sand", "step_path",
	"step_path", "step_wood", "step_water", "step_water"]   ## indexé par WorldLayout.Ground

var terrain: Terrain
var rules: WorldRules
var sounds = null            ## SoundBank (chargée par chemin : l'audio reste facultatif)
var fx = null                ## FxLayer (optionnel)
var ambient = null           ## AmbientLife (optionnel)
var day_night = null         ## DayNight (optionnel)
var ambience = null          ## Ambience (optionnel)
var entities := {}           ## clé -> WorldEntity (présents et absents)
var quality := {}

var _built := false
var _rng := RandomNumberGenerator.new()
var _audio_rng := RandomNumberGenerator.new()
var _kind_counts := {}
var _created := 0                            ## compteur de créations pendant la vie
var _index := {}                             ## Vector2i -> Array (objets statiques)
var _dynamic: Array[WorldEntity] = []        ## objets mobiles et êtres vivants
var _water_info := {}                        ## clé -> {offset, half, in_water}
var _shadow_cache := {}                      ## clé -> Vector4(x, y, z, sol)
var _occupied: Array[Vector3] = []           ## génération : (x, z, rayon) des emprises
var _tree_pts: Array[Vector2] = []           ## génération : pieds d'arbres (espacement)
var _woods_trees: Array[WorldEntity] = []
var _entity_root: Node3D
var _decor_root: Node3D
var _water_mesh: MeshInstance3D
var _water_mat: ShaderMaterial
var _ripples := PackedVector4Array()
var _ripple_next := 0
var _ripples_active := false
var _shadow_mm: MultiMesh
var _clouds: Array[Node3D] = []
var _players: Array[AudioStreamPlayer3D] = []
var _player_next := 0
var _last_update := 0.0
var _nest: WorldEntity
var _roof: MeshInstance3D
var _tweens := {}                            ## (clé, rôle) -> Tween en cours
var _ferns: Array[Transform3D] = []
var _reeds: Array[Transform3D] = []
var _lilies: Array[Transform3D] = []
var _gravity := 9.8

static var _shared_sounds = null


# =============================================================================================
# Construction
# =============================================================================================

## Construit le monde (synchrone). quality : préréglage de Config.quality().
func build(q: Dictionary = {}) -> void:
	var t0 := Time.get_ticks_msec()
	quality = q
	_rng.seed = 20261206
	_audio_rng.seed = 7
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_ripples.resize(6)
	_ripples.fill(Vector4(0, 0, -1, 0))
	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.generate()
	rules = WorldRules.new(self)
	_entity_root = Node3D.new()
	_entity_root.name = "Entities"
	add_child(_entity_root)
	_decor_root = Node3D.new()
	_decor_root.name = "Decor"
	add_child(_decor_root)
	var t1 := Time.get_ticks_msec()
	_place_nest()
	_place_meadow()
	_place_woods()
	_place_hill()
	_place_stream()
	_place_pond()
	_place_garden()
	_place_edges()
	var t2 := Time.get_ticks_msec()
	terrain.build_nodes()
	_build_water()
	_build_grass()
	_build_decor()
	_build_clouds()
	_build_shadow_layer()
	_setup_subsystems()
	_occupied.clear()
	_tree_pts.clear()
	_built = true
	_last_update = SimClock.world_time
	update_world(SimClock.world_time)
	Log.info("world", "monde construit : %d objets en %d ms (terrain %d ms, placement %d ms)" % [
		entities.size(), Time.get_ticks_msec() - t0, t1 - t0, t2 - t1])


func _exit_tree() -> void:
	# Ne pas laisser de tâche de génération des sons en suspens à la fermeture.
	if sounds and not sounds.ready and sounds._task >= 0:
		WorkerThreadPool.wait_for_task_completion(sounds._task)
		sounds._task = -1
		sounds.ready = true


# --- Outils de placement ---------------------------------------------------------------------

func _h(x: float, z: float) -> float:
	return terrain.height_at(x, z)


func _is_wet(x: float, z: float) -> bool:
	return terrain.height_at(x, z) < WorldLayout.WATER_LEVEL + 0.06 or terrain.is_water(x, z)


## Emplacement libre : dans le monde, au sec, hors chemin, hors des emprises déjà prises.
func _is_free(p: Vector2, r: float, path_margin := 1.1) -> bool:
	if absf(p.x) > WALL - 2.5 or absf(p.y) > WALL - 2.5:
		return false
	if path_margin > 0.0 and WorldLayout.path_distance(p) < WorldLayout.PATH_HALF_WIDTH + path_margin * 0.4 + r:
		return false
	if _is_wet(p.x, p.y):
		return false
	for o in _occupied:
		if (o.x - p.x) * (o.x - p.x) + (o.y - p.y) * (o.y - p.y) < (o.z + r) * (o.z + r):
			return false
	return true


func _reserve(p: Vector2, r: float) -> void:
	_occupied.append(Vector3(p.x, p.y, r))


## Cherche un emplacement libre près de p (spirale déterministe). Vector2.INF si aucun.
func _find_spot(p: Vector2, r: float, path_margin := 1.1, max_dist := 3.0) -> Vector2:
	if _is_free(p, r, path_margin):
		return p
	for k in range(1, 40):
		var d := max_dist * float(k) / 39.0
		var a := float(k) * 2.39996
		var q := p + Vector2(cos(a), sin(a)) * d
		if _is_free(q, r, path_margin):
			return q
	return Vector2.INF


## Crée un objet à sa place et l'enregistre (clé « <sorte>_<n> »).
func _add(kind: String, p: Vector2, yaw := 0.0, variant := -1, y := NAN) -> WorldEntity:
	var n := int(_kind_counts.get(kind, 0)) + 1
	_kind_counts[kind] = n
	var e := EntityFactory.create(kind, n if variant < 0 else variant, "%s_%d" % [kind, n])
	if e == null:
		return null
	e.node.position = Vector3(p.x, _h(p.x, p.y) if is_nan(y) else y, p.y)
	e.node.rotation.y = yaw
	e.home_position = e.node.position
	_entity_root.add_child(e.node)
	register_entity(e)
	_apply_visibility(e)
	return e


## Place un objet près de p s'il y a de la place ; peint son ombre au sol.
func _put(kind: String, p: Vector2, yaw := 0.0, reserve := 0.6, shadow := 0.0, shade := 0.3, path_margin := 1.1) -> WorldEntity:
	var q := _find_spot(p, reserve, path_margin)
	if q == Vector2.INF:
		Log.warn("world", "pas de place pour %s près de (%.1f, %.1f)" % [kind, p.x, p.y])
		return null
	var e := _add(kind, q, yaw)
	_reserve(q, reserve)
	if shadow > 0.0:
		terrain.add_shadow(q + Vector2(-0.15, -0.3), shadow, shade)
	return e


func _add_flower(kind: String, p: Vector2) -> WorldEntity:
	var e := _add(kind, p, _rng.randf() * TAU, _rng.randi() % 5)
	_reserve(p, 0.14)
	return e


func _is_tree_spot(p: Vector2, spacing: float) -> bool:
	for t in _tree_pts:
		if t.distance_squared_to(p) < spacing * spacing:
			return false
	return true


func _add_tree(kind: String, p: Vector2, variant: int) -> WorldEntity:
	var e := _add(kind, p, _rng.randf() * TAU, variant)
	_tree_pts.append(p)
	_reserve(p, 0.5)
	var r := {"tree": 2.0, "pine": 1.6, "birch": 1.5, "apple_tree": 2.0, "cherry_tree": 2.0, "big_tree": 3.2}
	terrain.add_shadow(p + Vector2(-0.3, -0.6), float(r.get(kind, 1.8)), 0.32)
	return e


# --- Zones ------------------------------------------------------------------------------------

func _place_nest() -> void:
	var home := WorldLayout.HOME
	var y := _h(home.x, home.y + 1.0)
	_nest = _add("nest", home, 0.0, 0, y)
	_roof = _nest.node.get_node_or_null("Roof")
	_reserve(home + Vector2(0, 1.0), 2.45)
	terrain.add_shadow(home + Vector2(-0.2, 0.9), 3.0, 0.42)
	var ft := y + PropMeshes.NEST_FLOOR_TOP
	_add("bed", home + Vector2(0.72, 1.72), 0.0, 0, ft)
	_add("table", home + Vector2(-0.9, 1.5), 0.0, 0, ft)
	_add("teacup", home + Vector2(-0.84, 1.45), 0.6, 0, ft + 0.47)
	# Lanterne et carillon encadrent l'entrée (ouverte au nord).
	var lp := home + Vector2(2.0, -1.4)
	_add("lantern", lp, PI, 0)
	_reserve(lp, 0.3)
	var cp := home + Vector2(-3.0, 0.9)
	_add("chime", cp, 0.0, 0)
	_reserve(cp, 0.3)
	var bp := home + Vector2(2.9, -3.4)
	_add("ball", bp, 0.0, 0, _h(bp.x, bp.y) + 0.15)
	_reserve(bp, 0.3)
	for spec in [["daisy", -3.6, 3.0], ["poppy", 3.4, 2.4], ["daisy", -3.4, -2.6], ["dandelion", 4.0, -0.4],
			["bluebell", -4.4, 1.2], ["daisy", 2.4, 3.9], ["poppy", 4.6, 0.8]]:
		var p := _find_spot(home + Vector2(spec[1], spec[2]), 0.14, 0.6, 1.5)
		if p != Vector2.INF:
			_add_flower(spec[0], p)


func _place_meadow() -> void:
	var c := WorldLayout.MEADOW
	_put("flat_rock", c + Vector2(-6.5, -2.5), 0.4, 1.1, 1.3, 0.28)
	_put("boulder", c + Vector2(7.5, -5.5), 1.1, 0.95, 1.2, 0.3)
	_put("boulder", c + Vector2(-9.0, 4.5), 2.3, 0.95, 1.2, 0.3)
	_put("stump", c + Vector2(5.5, 1.5), 0.3, 0.6, 0.8, 0.25)
	_put("stump", c + Vector2(-4.5, -7.5), 1.9, 0.6, 0.8, 0.25)
	_put("log", c + Vector2(-10.5, -1.5), 0.6, 1.1, 1.1, 0.25)
	# Fleurs en petits massifs, comme semées par le vent.
	var kinds := ["daisy", "daisy", "daisy", "poppy", "poppy", "bluebell", "bluebell", "dandelion", "dandelion", "tulip", "sunflower"]
	var placed := 0
	var guard := 0
	while placed < 25 and guard < 300:
		guard += 1
		var center := c + Vector2(_rng.randf_range(-12.0, 12.0), _rng.randf_range(-9.0, 9.0))
		var kind: String = "sunflower" if guard == 1 else kinds[_rng.randi() % kinds.size()]
		var n := _rng.randi_range(1, 2) if kind in ["tulip", "sunflower"] else _rng.randi_range(2, 5)
		for i in n:
			if placed >= 25:
				break
			var p := center + Vector2(_rng.randf_range(-1.1, 1.1), _rng.randf_range(-1.1, 1.1))
			if p.distance_to(c) < 14.0 and _is_free(p, 0.14, 1.0):
				_add_flower(kind, p)
				placed += 1


func _place_woods() -> void:
	var c := WorldLayout.WOODS
	var clearing := Vector2(-31.0, 0.5)
	var count := 0
	var guard := 0
	var variants := {"tree": 0, "pine": 0, "birch": 0}
	while count < 50 and guard < 4000:
		guard += 1
		var a := _rng.randf() * TAU
		var r := sqrt(_rng.randf()) * 20.5
		var p := c + Vector2(cos(a), sin(a)) * r
		if p.distance_to(clearing) < 5.6 or p.distance_to(WorldLayout.HOME) < 9.0:
			continue
		if WorldLayout.stream_distance(p) < 4.0 or not _is_tree_spot(p, 3.0) or not _is_free(p, 0.5, 2.2):
			continue
		var roll := _rng.randf()
		var kind := "tree" if roll < 0.45 else ("pine" if roll < 0.8 else "birch")
		var v: int = variants[kind]
		variants[kind] = v + 1
		_woods_trees.append(_add_tree(kind, p, v % (6 if kind == "tree" else 4)))
		count += 1
	# Champignons au pied des arbres.
	var mush := []
	for i in 6:
		mush.append("mushroom_red")
	for i in 5:
		mush.append("mushroom_brown")
	for i in 4:
		mush.append("mushroom_glow")
	for kind in mush:
		for attempt in 30:
			var t: WorldEntity = _woods_trees[_rng.randi() % _woods_trees.size()]
			var a := _rng.randf() * TAU
			var p := Vector2(t.node.position.x, t.node.position.z) + Vector2(cos(a), sin(a)) * _rng.randf_range(0.55, 0.95)
			if _is_free(p, 0.12, 0.8):
				_add(kind, p, _rng.randf() * TAU, _rng.randi() % 4)
				_reserve(p, 0.12)
				break
	# Tas de feuilles, troncs couchés, souches.
	_put("leaf_pile", Vector2(-28.4, 4.2), 0.0, 0.7)
	_put("leaf_pile", Vector2(-34.2, -3.4), 1.0, 0.7)
	_put("leaf_pile", Vector2(-25.6, -4.6), 2.0, 0.7)
	_put("log", Vector2(-37.5, 4.0), 0.3, 1.1, 1.1, 0.25)
	_put("log", Vector2(-27.5, -7.5), 1.2, 1.1, 1.1, 0.25)
	for i in 4:
		for attempt in 40:
			var a := _rng.randf() * TAU
			var p := c + Vector2(cos(a), sin(a)) * sqrt(_rng.randf()) * 17.0
			if p.distance_to(clearing) > 3.5 and _is_free(p, 0.6, 1.5):
				_put("stump", p, _rng.randf() * TAU, 0.6, 0.8, 0.25)
				break
	# Buissons de lisière, côté prairie et nid.
	for i in 6:
		var a := deg_to_rad(-55.0 + i * 22.0 + _rng.randf_range(-6.0, 6.0))
		var p := c + Vector2(cos(a), sin(a)) * _rng.randf_range(18.5, 21.0)
		_put("bush", p, _rng.randf() * TAU, 0.7, 0.9, 0.3)
	# Quelques pommes de pin au sol, sous les pins.
	var cones := 0
	for t in _woods_trees:
		if cones >= 5:
			break
		if t.kind != "pine" or _rng.randf() < 0.4:
			continue
		var a := _rng.randf() * TAU
		var p := Vector2(t.node.position.x, t.node.position.z) + Vector2(cos(a), sin(a)) * _rng.randf_range(0.7, 1.4)
		if _is_free(p, 0.1, 0.6):
			_add("pinecone", p, _rng.randf() * TAU, cones, _h(p.x, p.y) + 0.05)
			_reserve(p, 0.1)
			cones += 1
	# Fougères (décor).
	var ferns := 0
	guard = 0
	while ferns < 46 and guard < 2000:
		guard += 1
		var a := _rng.randf() * TAU
		var p := c + Vector2(cos(a), sin(a)) * sqrt(_rng.randf()) * 19.5
		if p.distance_to(clearing) < 2.5 or not _is_free(p, 0.3, 1.0):
			continue
		var s := _rng.randf_range(0.8, 1.35)
		_ferns.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(p.x, _h(p.x, p.y) - 0.02, p.y)))
		ferns += 1


func _place_hill() -> void:
	var top := WorldLayout.HILL
	var tree_p := top + Vector2(-0.8, -1.0)
	var big := _add_tree("big_tree", tree_p, 7)
	big.node.rotation.y = 0.0
	# Balançoire suspendue à une branche, côté sud-est (vers la fin du chemin).
	var d := Vector2(0.7, 0.71).normalized()
	var sp := tree_p + d * 2.45
	var yaw := atan2(-d.y, d.x)
	var swing := _add("swing", sp, yaw, 0)
	_reserve(sp, 0.8)
	_add_swing_branch(big, swing, d)
	for spec in [[-6.0, 3.0, 0.4], [5.0, -4.5, 1.7], [-4.5, -7.0, 2.6]]:
		_put("boulder", top + Vector2(spec[0], spec[1]), spec[2], 0.95, 1.2, 0.3)
	var birches := 0
	var guard := 0
	while birches < 5 and guard < 400:
		guard += 1
		var a := _rng.randf() * TAU
		var p := top + Vector2(cos(a), sin(a)) * _rng.randf_range(6.5, 12.5)
		if _is_tree_spot(p, 3.5) and _is_free(p, 0.5, 1.8):
			_add_tree("birch", p, birches % 4)
			birches += 1
	var bells := 0
	guard = 0
	while bells < 7 and guard < 300:
		guard += 1
		var a := _rng.randf() * TAU
		var p := top + Vector2(cos(a), sin(a)) * _rng.randf_range(2.5, 7.0)
		if _is_free(p, 0.14, 0.8):
			_add_flower("bluebell", p)
			bells += 1
	# Banc avec vue vers le sud (la prairie et le nid).
	_put("bench", top + Vector2(3.8, 2.4), 0.0, 0.8, 0.9, 0.25, 0.6)


## Branche ajoutée au grand arbre, à la hauteur exacte du haut des cordes de la balançoire.
func _add_swing_branch(tree: WorldEntity, swing: WorldEntity, d: Vector2) -> void:
	var base := tree.node.global_position
	var sw := swing.node.global_position
	var rope_y := sw.y + EntityFactory.SWING_TOP
	var dir := Vector3(d.x, 0.0, d.y)
	var reach := MathX.flat(sw - base).length()
	var pts := PackedVector3Array()
	var radii := PackedFloat32Array()
	var prof := [[0.1, rope_y - 0.55, 0.17], [0.6, rope_y - 0.18, 0.13], [reach - 0.6, rope_y + 0.04, 0.085],
		[reach - 0.21, rope_y + 0.05, 0.07], [reach + 0.21, rope_y + 0.05, 0.065], [reach + 0.6, rope_y + 0.13, 0.045]]
	for pr in prof:
		pts.append(Vector3(base.x, 0.0, base.z) + dir * float(pr[0]) + Vector3(0, float(pr[1]), 0))
		radii.append(float(pr[2]))
	var m := MeshKit.new()
	m.add_tube(Transform3D.IDENTITY, pts, radii, 7, Palette.BARK.darkened(0.05), Palette.BARK, false, true)
	# Un petit rameau feuillu au bout.
	m.add_blob(MeshKit.xf(pts[pts.size() - 1] + Vector3(0.1, 0.12, 0)), Vector3(0.32, 0.24, 0.3), 1, Palette.LEAF_DARK, Palette.LEAF_LIGHT, 0.12, 2.0, 5)
	var mi := MeshInstance3D.new()
	mi.name = "SwingBranch"
	mi.mesh = m.commit()
	mi.material_override = Mats.toon(1.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decor_root.add_child(mi)


func _place_stream() -> void:
	# Pont au croisement du chemin 2 : extrémités posées sur les berges.
	var path: Array = WorldLayout.PATHS[1]
	var dir: Vector2 = (path[3] - path[2]).normalized()
	var half := EntityFactory.BRIDGE_LENGTH * 0.5
	var pa := WorldLayout.BRIDGE - dir * half
	var pb := WorldLayout.BRIDGE + dir * half
	var ha := _h(pa.x, pa.y)
	var hb := _h(pb.x, pb.y)
	var bridge := _add("bridge", WorldLayout.BRIDGE, atan2(-dir.y, dir.x), 0, (ha + hb) * 0.5 - EntityFactory.BRIDGE_DECK + 0.015)
	bridge.node.rotate_object_local(Vector3(0, 0, 1), atan2(hb - ha, EntityFactory.BRIDGE_LENGTH))
	bridge.home_position = bridge.node.position
	_reserve(WorldLayout.BRIDGE, half + 0.3)
	# Pierres de gué en travers du ruisseau (trop profond pour patauger).
	var t := _stream_tangent(WorldLayout.STONES)
	var perp := Vector2(t.y, -t.x)
	for i in 3:
		var p := WorldLayout.STONES + perp * (i - 1) * 0.95
		_add("stepping_stone", p, _rng.randf() * TAU, i, WorldLayout.WATER_LEVEL)
		_reserve(p, 0.35)
	# Roseaux sur les berges.
	var reeds := 0
	var guard := 0
	while reeds < 12 and guard < 600:
		guard += 1
		var k := _rng.randi() % (WorldLayout.STREAM.size() - 1)
		var a: Vector2 = WorldLayout.STREAM[k]
		var b: Vector2 = WorldLayout.STREAM[k + 1]
		var q := a.lerp(b, _rng.randf())
		var n := (b - a).normalized()
		var p := q + Vector2(n.y, -n.x) * (1.0 if _rng.randf() < 0.5 else -1.0) * _rng.randf_range(1.5, 2.3)
		var h := _h(p.x, p.y)
		if h < -0.12 or h > 0.16 or WorldLayout.path_distance(p) < 2.0:
			continue
		if p.distance_to(WorldLayout.BRIDGE) < 3.2 or p.distance_to(WorldLayout.STONES) < 2.5:
			continue
		_reeds.append(_decor_xf(p, h, _rng.randf_range(0.8, 1.15)))
		reeds += 1
	# Rochers autour de la source.
	for a in [0.4, 2.3, 3.9]:
		var p := WorldLayout.SPRING + Vector2(cos(a), sin(a)) * 3.3
		_put("boulder", p, a * 1.7, 0.8, 1.0, 0.28, 0.6)


func _place_pond() -> void:
	var pond := WorldLayout.POND
	# Galets et coquillages sur le sable sec du rivage.
	var need := {"pebble": 8, "shell": 5}
	for kind in ["pebble", "shell"]:
		var n := 0
		var guard := 0
		while n < int(need[kind]) and guard < 3000:
			guard += 1
			var a := _rng.randf() * TAU
			var p := pond + Vector2(cos(a) * WorldLayout.POND_RADII.x, sin(a) * WorldLayout.POND_RADII.y) * _rng.randf_range(0.95, 1.22)
			var h := _h(p.x, p.y)
			if terrain.ground_at(p.x, p.y) != WorldLayout.Ground.SAND or h < 0.05 or h > 0.3:
				continue
			if not _is_free(p, 0.32, 0.3):
				continue
			_add(kind, p, _rng.randf() * TAU, n, h + 0.045)
			_reserve(p, 0.32)
			n += 1
	# Seau au bout du chemin de la plage, sur le sable sec.
	var path: Array = WorldLayout.PATHS[3]
	var end: Vector2 = path[path.size() - 1]
	var prev: Vector2 = path[path.size() - 2]
	for k in 40:
		var p := end.lerp(prev, k * 0.025) + Vector2(0.0, 0.7)
		if _h(p.x, p.y) > 0.07 and _is_free(p, 0.2, 0.0):
			_add("bucket", p, 0.5, 0, _h(p.x, p.y) + 0.02)
			_reserve(p, 0.25)
			break
	_put("boulder", pond + Vector2(10.5, -7.5), 0.9, 0.95, 1.2, 0.3)
	_put("log", pond + Vector2(3.0, 11.5), 2.6, 1.1, 1.1, 0.25)
	# Nénuphars et roseaux (décor).
	var guard := 0
	while _lilies.size() < 11 and guard < 500:
		guard += 1
		var a := _rng.randf() * TAU
		var p := pond + Vector2(cos(a) * WorldLayout.POND_RADII.x, sin(a) * WorldLayout.POND_RADII.y) * sqrt(_rng.randf()) * 0.8
		if terrain.water_depth_at(p.x, p.y) < 0.3:
			continue
		var ok := true
		for l in _lilies:
			if Vector2(l.origin.x, l.origin.z).distance_to(p) < 1.3:
				ok = false
		if ok:
			_lilies.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU), Vector3(p.x, WorldLayout.WATER_LEVEL + 0.012, p.y)))
	guard = 0
	var reeds := 0
	while reeds < 12 and guard < 800:
		guard += 1
		var a := _rng.randf_range(0.1, 0.95) * PI if _rng.randf() < 0.7 else _rng.randf_range(1.3, 1.85) * PI
		var p := pond + Vector2(cos(a) * WorldLayout.POND_RADII.x, sin(a) * WorldLayout.POND_RADII.y) * _rng.randf_range(0.9, 1.1)
		var h := _h(p.x, p.y)
		if h < -0.14 or h > 0.12:
			continue
		_reeds.append(_decor_xf(p, h, _rng.randf_range(0.85, 1.2)))
		reeds += 1


func _place_garden() -> void:
	var g := WorldLayout.GARDEN
	var x0 := g.position.x
	var z0 := g.position.y
	var x1 := g.end.x
	var z1 := g.end.y
	var gate_z := -9.8
	var gate_half := 1.05
	_fence(Vector2(x0, z0), Vector2(x1, z0))
	_fence(Vector2(x1, z0), Vector2(x1, z1))
	_fence(Vector2(x1, z1), Vector2(x0, z1))
	_fence(Vector2(x0, z1), Vector2(x0, gate_z + gate_half))
	_fence(Vector2(x0, gate_z - gate_half), Vector2(x0, z0))
	_reserve(Vector2(x0 - 0.6, gate_z), 0.9)   # passage du portail dégagé
	# Plates-bandes (voir WorldLayout.ground_raw) : tulipes, lavandes, tournesols.
	var beds := [
		["tulip", 32.5, -14.3], ["lavender", 34.5, -14.0], ["lavender", 32.6, -11.3], ["tulip", 34.4, -11.0],
		["tulip", 32.4, -8.2], ["lavender", 34.6, -8.0], ["lavender", 32.5, -5.4], ["tulip", 34.5, -5.6],
		["sunflower", 39.3, -13.6], ["sunflower", 40.6, -13.2], ["sunflower", 41.8, -13.7],
		["lavender", 39.4, -7.9], ["tulip", 41.6, -8.1], ["tulip", 39.6, -5.6], ["lavender", 41.5, -5.5],
	]
	for b in beds:
		var p := Vector2(float(b[1]) + _rng.randf_range(-0.25, 0.25), float(b[2]) + _rng.randf_range(-0.25, 0.25))
		_add_flower(b[0], p)
	for spec in [["bush_blue", 36.9, -15.9], ["bush_blue", 43.2, -10.3], ["bush_red", 43.2, -13.6], ["bush_red", 43.2, -6.8]]:
		var p := Vector2(spec[1], spec[2])
		_add(spec[0], p, _rng.randf() * TAU)
		_reserve(p, 0.6)
		terrain.add_shadow(p + Vector2(-0.1, -0.2), 0.9, 0.3)
	var apple := _add_tree("apple_tree", Vector2(37.0, -10.0), 3)
	apple.node.rotation.y = 0.0
	_add_tree("cherry_tree", Vector2(27.4, -14.6), 4)
	var bench := _add("bench", Vector2(37.0, -3.85), PI)
	_reserve(Vector2(37.0, -3.85), 0.7)
	terrain.add_shadow(Vector2(37.0, -4.1), 0.9, 0.22)
	_add("watering_can", Vector2(35.95, -7.9), 0.8, 0, _h(35.95, -7.9) + 0.02)
	_reserve(Vector2(35.95, -7.9), 0.25)


## Section de clôture (décor + collision) entre a et b.
func _fence(a: Vector2, b: Vector2) -> void:
	var length := a.distance_to(b)
	var mid := (a + b) * 0.5
	var dir := (b - a) / length
	var y := _h(mid.x, mid.y)
	var xf := Transform3D(Basis(Vector3.UP, atan2(-dir.y, dir.x)), Vector3(mid.x, y, mid.y))
	var body := StaticBody3D.new()
	body.name = "Fence"
	body.collision_layer = EntityFactory.LAYER_STATIC
	body.collision_mask = 0
	body.transform = xf
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(length, 0.8, 0.14)
	cs.shape = box
	cs.position = Vector3(0, 0.4, 0)
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	mi.mesh = PropMeshes.fence_section(length)
	mi.material_override = Mats.toon(0.8)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = MEDIUM_RANGE
	body.add_child(mi)
	_decor_root.add_child(body)
	var steps := int(length / 1.5)
	for i in steps + 1:
		_reserve(a.lerp(b, float(i) / maxf(steps, 1)), 0.25)


func _place_edges() -> void:
	# Murs invisibles : la zone praticable s'arrête à |x|, |z| = 56.
	for side in 4:
		var body := StaticBody3D.new()
		body.name = "Wall"
		body.collision_layer = EntityFactory.LAYER_STATIC
		body.collision_mask = 0
		body.set_meta("wall", true)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var along := WALL * 2.0 + 4.0
		box.size = Vector3(along, 40.0, 2.0) if side < 2 else Vector3(2.0, 40.0, along)
		cs.shape = box
		body.add_child(cs)
		var s := -1.0 if side % 2 == 0 else 1.0
		body.position = Vector3(0, 10.0, s * (WALL + 1.0)) if side < 2 else Vector3(s * (WALL + 1.0), 10.0, 0)
		_decor_root.add_child(body)
	# Anneau d'arbres décoratifs sur les collines du bord (visuel seul, instancié).
	var groups := {}
	for row in 2:
		var dist := 58.0 + row * 3.6
		var t := -dist
		while t < dist:
			for side in 4:
				var p: Vector2
				match side:
					0: p = Vector2(t, -dist)
					1: p = Vector2(dist, t)
					2: p = Vector2(-t, dist)
					_: p = Vector2(-dist, -t)
				p += Vector2(_rng.randf_range(-1.2, 1.2), _rng.randf_range(-1.2, 1.2))
				var roll := _rng.randf()
				var gk := "r%d" % (_rng.randi() % 3) if roll < 0.6 else "p%d" % (_rng.randi() % 2)
				var s := _rng.randf_range(0.95, 1.45)
				var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(p.x, _h(p.x, p.y) - 0.1, p.y))
				if not groups.has(gk):
					groups[gk] = []
				groups[gk].append(xf)
			t += _rng.randf_range(3.2, 4.6)
	var keys := groups.keys()
	keys.sort()
	for gk in keys:
		var v := int(gk.substr(1))
		var parts: Array = PropMeshes.tree_round(v, Palette.LEAF_DARK, Palette.LEAF_LIGHT) if gk.begins_with("r") else PropMeshes.tree_pine(v)
		_make_mm(parts[0], groups[gk], Mats.toon(1.0), 0.0, "EdgeTrunks")
		_make_mm(parts[1], groups[gk], Mats.toon(1.0, 0.02), 0.0, "EdgeCrowns")


func _decor_xf(p: Vector2, y: float, s: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(p.x, y, p.y))


func _make_mm(mesh: Mesh, xforms: Array, mat: Material, range_end: float, node_name := "Decor") -> MultiMeshInstance3D:
	if xforms.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = range_end
	_decor_root.add_child(mmi)
	return mmi


# --- Eau, herbe, décor, nuages -----------------------------------------------------------------

## Maillage d'eau limité aux zones d'eau (quads dont un sommet est sous l'eau, plus une marge).
func _build_water() -> void:
	var res := Terrain.RES
	var q := res - 1
	var wet := PackedByteArray()
	wet.resize(q * q)
	for j in q:
		for i in q:
			var k := j * res + i
			var m := minf(minf(terrain.heights[k], terrain.heights[k + 1]), minf(terrain.heights[k + res], terrain.heights[k + res + 1]))
			if m < WorldLayout.WATER_LEVEL + 0.02:
				wet[j * q + i] = 1
	var grown := wet.duplicate()
	for j in q:
		for i in q:
			if wet[j * q + i] == 1:
				for dj in range(-1, 2):
					for di in range(-1, 2):
						var ii := i + di
						var jj := j + dj
						if ii >= 0 and jj >= 0 and ii < q and jj < q:
							grown[jj * q + ii] = 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var vmap := {}
	for j in q:
		for i in q:
			if grown[j * q + i] == 0:
				continue
			var corner := []
			for c in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i, j + 1), Vector2i(i + 1, j + 1)]:
				var vk: int = c.y * res + c.x
				if not vmap.has(vk):
					vmap[vk] = verts.size()
					verts.append(Vector3(c.x - WorldLayout.HALF, WorldLayout.WATER_LEVEL, c.y - WorldLayout.HALF))
					normals.append(Vector3.UP)
				corner.append(vmap[vk])
			idx.append_array([corner[0], corner[1], corner[2], corner[1], corner[3], corner[2]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_water_mat = Mats.water(terrain.height_texture, Rect2(-64.5, -64.5, 129.0, 129.0), WorldLayout.WATER_LEVEL)
	_water_mesh = MeshInstance3D.new()
	_water_mesh.name = "Water"
	_water_mesh.mesh = mesh
	_water_mesh.material_override = _water_mat
	_water_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_water_mesh)
	_push_ripples()


## Touffes d'herbe instanciées par blocs de 32 m (courtes / hautes selon le sol).
func _build_grass() -> void:
	var density := float(quality.get("tuft_density", 0.7))
	if density <= 0.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 9091
	var mat := Mats.toon(0.0, 0.03)
	for bj in 4:
		for bi in 4:
			var x0 := -WorldLayout.HALF + bi * 32.0
			var z0 := -WorldLayout.HALF + bj * 32.0
			var short_xf := []
			var tall_xf := []
			var n := int(32.0 * 32.0 * density * 0.75)
			for k in n:
				var x := x0 + rng.randf() * 32.0
				var z := z0 + rng.randf() * 32.0
				var keep := rng.randf()
				if absf(x) > 61.0 or absf(z) > 61.0:
					continue
				var g := terrain.ground_at(x, z)
				var tall := g == WorldLayout.Ground.TALL_GRASS
				if not tall and (g != WorldLayout.Ground.GRASS or keep > 0.5):
					continue
				var s := rng.randf_range(0.75, 1.3)
				var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.85, 1.2), s)), Vector3(x, terrain.height_at(x, z) - 0.02, z))
				if tall:
					tall_xf.append(xf)
				else:
					short_xf.append(xf)
			var v := (bi + bj * 2) % 3
			_make_mm(PropMeshes.grass_tuft(v, false), short_xf, mat, 58.0, "Grass")
			_make_mm(PropMeshes.grass_tuft(v, true), tall_xf, mat, 58.0, "TallGrass")


## Fougères, roseaux et nénuphars (décor instancié).
func _build_decor() -> void:
	for v in 2:
		var part := []
		for i in _ferns.size():
			if i % 2 == v:
				part.append(_ferns[i])
		_make_mm(PropMeshes.fern(v), part, Mats.toon(0.45, 0.02), 50.0, "Ferns")
	for v in 2:
		var part := []
		for i in _reeds.size():
			if i % 2 == v:
				part.append(_reeds[i])
		_make_mm(PropMeshes.reeds(v), part, Mats.toon(0.5, 0.04), 55.0, "Reeds")
	for v in 3:
		var part := []
		for i in _lilies.size():
			if i % 3 == v:
				part.append(_lilies[i])
		_make_mm(PropMeshes.lily_pad(v * 3 if v == 0 else v), part, Mats.toon(0.6), 70.0, "Lilies")


func _build_clouds() -> void:
	var mat := Mats.toon(0.5, 0.0, 0.0)
	for i in 7:
		var mi := MeshInstance3D.new()
		mi.name = "Cloud"
		mi.mesh = PropMeshes.cloud(i)
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var a := TAU * i / 7.0 + _rng.randf_range(-0.3, 0.3)
		var r := _rng.randf_range(18.0, 48.0)
		mi.position = Vector3(cos(a) * r, _rng.randf_range(26.0, 34.0), sin(a) * r)
		mi.rotation.y = _rng.randf() * TAU
		var s := _rng.randf_range(0.8, 1.25)
		mi.scale = Vector3(s, s * 0.9, s)
		add_child(mi)
		_clouds.append(mi)


## Ombres portées dessinées des objets mobiles et vivants : une seule MultiMesh.
func _build_shadow_layer() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(1, 1)
	_shadow_mm = MultiMesh.new()
	_shadow_mm.transform_format = MultiMesh.TRANSFORM_3D
	_shadow_mm.mesh = plane
	_shadow_mm.instance_count = MAX_SHADOWS
	_shadow_mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "BlobShadows"
	mmi.multimesh = _shadow_mm
	mmi.material_override = Mats.blob_shadow(0.3)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-70, -5, -70), Vector3(140, 20, 140))
	add_child(mmi)


func _setup_audio() -> void:
	if bool(quality.get("sounds", true)):
		if _shared_sounds == null:
			# La banque dépend de Synth : les deux doivent se compiler.
			var sb := _load_script(SOUND_BANK_PATH) if _load_script(SYNTH_PATH) else null
			if sb:
				_shared_sounds = sb.new()
				_shared_sounds.generate_async()
		sounds = _shared_sounds
	var bus := "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	for i in SFX_POOL:
		var p := AudioStreamPlayer3D.new()
		p.name = "Sfx%d" % i
		p.bus = bus
		p.unit_size = 3.0
		p.max_distance = 40.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p)
		_players.append(p)


## Sous-systèmes optionnels (§2.1), chargés par chemin et gardés non typés.
func _setup_subsystems() -> void:
	var amb_script := _load_script(AMBIENCE_PATH)
	if amb_script:
		for m in amb_script.get_script_method_list():
			if str(m.get("name", "")) == "ensure_buses":
				amb_script.call("ensure_buses")
				break
	_setup_audio()
	fx = _instantiate(FX_PATH, "FxLayer")
	day_night = _instantiate(DAY_NIGHT_PATH, "DayNight")
	if day_night and day_night.has_method("setup"):
		day_night.setup(self)
	ambient = _instantiate(AMBIENT_PATH, "AmbientLife")
	if ambient and ambient.has_method("setup"):
		ambient.setup(self, quality)
	if amb_script:
		ambience = _instantiate(AMBIENCE_PATH, "Ambience")
		if ambience and ambience.has_method("setup"):
			ambience.setup(self)
	for e in entities.values():
		if e.prop("light_toggle", false):
			set_lantern_lit(e, bool(e.state.get("lit", true)))


func _load_script(path: String) -> Script:
	if not ResourceLoader.exists(path):
		return null
	var scr = load(path)
	if scr == null or not (scr is Script) or not scr.can_instantiate():
		Log.warn("world", "sous-système indisponible : %s" % path)
		return null
	return scr


func _instantiate(path: String, node_name: String) -> Node:
	var scr := _load_script(path)
	if scr == null:
		return null
	var n = scr.new()
	if not (n is Node):
		return null
	n.name = node_name
	add_child(n)
	return n


# =============================================================================================
# Requêtes
# =============================================================================================

func register_entity(e: WorldEntity) -> void:
	if e == null:
		return
	if e.key == "":
		var n := int(_kind_counts.get(e.kind, 0)) + 1
		_kind_counts[e.kind] = n
		e.key = "%s_%d" % [e.kind, n]
	entities[e.key] = e
	if e.node:
		e.node.set_meta("entity_key", e.key)
		if e.node.get_parent() == null:
			_entity_root.add_child(e.node)
		if e.home_position == Vector3.ZERO and e.node.is_inside_tree():
			e.home_position = e.node.global_position
	if e.movable or bool(e.prop("alive", false)):
		if not _dynamic.has(e):
			_dynamic.append(e)
		if e.node is RigidBody3D:
			_water_info[e.key] = _make_water_info(e)
	else:
		var p := e.position()
		var c := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		if not _index.has(c):
			_index[c] = []
		_index[c].append(e)


func entity_by_key(key: String) -> WorldEntity:
	return entities.get(key)


func entity_of_collider(o: Object) -> WorldEntity:
	var n := o as Node
	var guard := 0
	while n != null and guard < 4:
		if n.has_meta("entity_key"):
			return entities.get(str(n.get_meta("entity_key")))
		n = n.get_parent()
		guard += 1
	return null


## Objets présents dont l'emprise touche le disque (pos, radius) (distance horizontale).
func entities_near(pos: Vector3, radius: float) -> Array[WorldEntity]:
	var out: Array[WorldEntity] = []
	var reach := radius + MAX_RADIUS
	var c0 := Vector2i(floori((pos.x - reach) / CELL), floori((pos.z - reach) / CELL))
	var c1 := Vector2i(floori((pos.x + reach) / CELL), floori((pos.z + reach) / CELL))
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			var arr = _index.get(Vector2i(cx, cz))
			if arr == null:
				continue
			for e in arr:
				if e.present and _touches(e, pos, radius):
					out.append(e)
	for e in _dynamic:
		if e.present and _touches(e, pos, radius):
			out.append(e)
	return out


func _touches(e: WorldEntity, pos: Vector3, radius: float) -> bool:
	var p := e.position()
	return Vector2(p.x - pos.x, p.z - pos.z).length() - e.radius <= radius


func raycast(from: Vector3, to: Vector3, mask := 1 | 2) -> Dictionary:
	if not is_inside_tree():
		return {}
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	return get_world_3d().direct_space_state.intersect_ray(q)


func height_at(x: float, z: float) -> float:
	return terrain.height_at(x, z)


func ground_at(x: float, z: float) -> int:
	return terrain.ground_at(x, z)


func water_depth_at(x: float, z: float) -> float:
	return terrain.water_depth_at(x, z)


func near_water(pos: Vector3, radius: float) -> bool:
	if terrain.water_depth_at(pos.x, pos.z) > 0.03:
		return true
	for ring in [0.5, 1.0]:
		for k in 8:
			var a := TAU * k / 8.0
			var x := pos.x + cos(a) * radius * float(ring)
			var z := pos.z + sin(a) * radius * float(ring)
			if terrain.is_water(x, z) or terrain.water_depth_at(x, z) > 0.03:
				return true
	return false


## Position de réveil de Lumi : dans le nid, sur le plancher, près du lit.
func spawn_point() -> Vector3:
	if _nest and _nest.node:
		return _nest.node.global_transform * Vector3(0.15, PropMeshes.NEST_FLOOR_TOP + 0.02, 0.95)
	return Vector3(WorldLayout.HOME.x, height_at(WorldLayout.HOME.x, WorldLayout.HOME.y) + 0.2, WorldLayout.HOME.y)


func walkable_bounds() -> Rect2:
	return Rect2(-WALL, -WALL, WALL * 2.0, WALL * 2.0)


## 0 le jour … 1 la nuit.
func night() -> float:
	if day_night != null and day_night.get("night") != null:
		return float(day_night.get("night"))
	return 1.0 - SimClock.daylight()


## Masque le toit du nid quand la caméra entre dans son volume (+0,3 m) ou passe dessous.
## target (facultatif) : point regardé ; si le toit le cache depuis la caméra, il est masqué.
func set_camera_position(p: Vector3, target := Vector3.INF) -> void:
	if _roof == null or _nest == null:
		return
	var l := _nest.node.global_transform.affine_inverse() * p
	var c := PropMeshes.NEST_ROOF_CENTER
	var r := PropMeshes.NEST_ROOF_RADII + Vector3(0.3, 0.3, 0.3)
	var flat := Vector2((l.x - c.x) / r.x, (l.z - c.z) / r.z).length()
	var hide := flat < 1.0 and l.y < c.y + r.y
	if not hide and target != Vector3.INF:
		# Le toit s'efface dès qu'il s'interpose entre la caméra et Lumi, que Lumi soit dessous ou
		# juste à côté. Rayons agrandis : le maillage déborde des rayons nominaux du dôme.
		var lt := _nest.node.global_transform.affine_inverse() * target
		var underside := c.y - PropMeshes.NEST_ROOF_RADII.y * PropMeshes.NEST_ROOF_UNDERSIDE - 0.15
		hide = _segment_hits_ellipsoid(l, lt, c, r, underside)
	_roof.visible = not hide


## Vrai si le segment a→b traverse l'ellipsoïde (centre c, rayons r), en ignorant les points situés
## sous min_y (le dessous aplati du dôme n'est pas plein).
static func _segment_hits_ellipsoid(a: Vector3, b: Vector3, c: Vector3, r: Vector3, min_y := -INF) -> bool:
	for i in 25:
		var p := a.lerp(b, i / 24.0)
		if p.y < min_y:
			continue
		if ((p - c) / r).length_squared() < 1.0:
			return true
	return false


# =============================================================================================
# Sons et effets
# =============================================================================================

## Joue un son de la banque et émet toujours Events.world_sound.
func play_sound(kind: String, pos: Vector3, loudness: float) -> void:
	Events.world_sound.emit(pos, loudness, kind)
	if sounds == null or _players.is_empty():
		return
	if not sounds.ready and not sounds.poll():
		return
	var stream: AudioStream = sounds.get_sound(kind)
	if stream == null:
		return
	var player := _players[_player_next]
	for i in _players.size():
		var cand := _players[(_player_next + i) % _players.size()]
		if not cand.playing:
			player = cand
			break
	_player_next = (_players.find(player) + 1) % _players.size()
	player.stream = stream
	player.position = pos
	player.volume_db = linear_to_db(clampf(loudness, 0.03, 1.0)) - 2.0
	player.pitch_scale = _audio_rng.randf_range(0.94, 1.06)
	player.play()


func footstep(pos: Vector3, ground: int, loudness: float) -> void:
	var name: String = STEP_SOUNDS[clampi(ground, 0, STEP_SOUNDS.size() - 1)]
	play_sound(name, pos, loudness)
	if name == "step_water":
		add_ripple(pos.x, pos.z, 0.25 + loudness * 0.3)


## Rond dans l'eau (6 ronds au plus, le plus ancien est remplacé).
func add_ripple(x: float, z: float, strength: float) -> void:
	if _ripples.is_empty():
		return
	var slot := _ripple_next
	var oldest := -1.0
	for i in _ripples.size():
		var r := _ripples[i]
		if r.w <= 0.0 or r.z < 0.0:
			slot = i
			break
		if r.z > oldest:
			oldest = r.z
			slot = i
	_ripples[slot] = Vector4(x, z, 0.0, clampf(strength, 0.05, 1.0))
	_ripple_next = (slot + 1) % _ripples.size()
	_ripples_active = true
	_push_ripples()


func _push_ripples() -> void:
	if _water_mat:
		_water_mat.set_shader_parameter("ripples", _ripples)


func puff(pos: Vector3, color: Color, count := 8) -> void:
	if fx and fx.has_method("puff"):
		fx.puff(pos, color, count)


func sparkle(pos: Vector3) -> void:
	if fx and fx.has_method("sparkle"):
		fx.sparkle(pos)
	play_sound("sparkle", pos, 0.15)


## Tas de feuilles dispersé : envol de feuilles, le tas s'aplatit (restauré par update_world).
func scatter_leaves(e: WorldEntity) -> void:
	var p := e.position()
	if fx and fx.has_method("leaves"):
		fx.leaves(p + Vector3(0, 0.25, 0), 18, 1.3)
	play_sound("rustle", p, 0.55)
	var mi := _mesh_of(e, "Leaves")
	if mi:
		var tw := _new_tween(e.key, "leaves")
		tw.tween_property(mi, "scale", Vector3(1.4, 0.28, 1.4), 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Secoue le houppier d'un arbre ou un buisson (et fait tomber quelques feuilles).
func shake_visual(e: WorldEntity, strength: float) -> void:
	var mi := _mesh_of(e, "Crown")
	if mi == null:
		mi = _mesh_of(e, "Mesh")
	if mi == null:
		return
	var base_pos: Vector3 = mi.get_meta("base_pos", mi.position)
	var base_scale: Vector3 = mi.get_meta("base_scale", mi.scale)
	mi.set_meta("base_pos", base_pos)
	mi.set_meta("base_scale", base_scale)
	mi.position = base_pos
	mi.scale = base_scale
	var amp := 0.07 * clampf(strength, 0.2, 1.5) * (2.0 if e.kind in TREE_KINDS else 1.0)
	var tw := _new_tween(e.key, "shake")
	for i in 6:
		var k := (1.0 - i / 6.0) * amp
		var off := Vector3((1.0 if i % 2 == 0 else -1.0) * k, 0.0, (0.5 if i % 3 == 0 else -0.5) * k)
		tw.tween_property(mi, "position", base_pos + off, 0.07)
	tw.tween_property(mi, "position", base_pos, 0.1)
	var tw2 := _new_tween(e.key, "shake_scale")
	tw2.tween_property(mi, "scale", base_scale * Vector3(1.04, 0.97, 1.04), 0.12)
	tw2.tween_property(mi, "scale", base_scale, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	if fx and fx.has_method("leaves"):
		var top := e.position() + Vector3(0, maxf(e.top_height, 0.5), 0)
		fx.leaves(top, int(6 * strength) + 2, 1.2 if e.kind in TREE_KINDS else 0.6)


## Verser de l'eau : gouttes du récipient tenu vers la cible (ou le sol devant).
func pour_visual(actor: Node3D, target: WorldEntity) -> void:
	if actor == null:
		return
	var from := actor.global_position + Vector3(0, 0.35, 0) - actor.global_basis.z * 0.18
	var to := from - actor.global_basis.z * 0.3 + Vector3(0, -0.35, 0)
	if target != null:
		to = target.position() + Vector3(0, target.top_height * 0.6, 0)
	if fx and fx.has_method("drops"):
		fx.drops(from, to, 14)
	if terrain.water_depth_at(to.x, to.z) > 0.0:
		add_ripple(to.x, to.z, 0.3)


func set_lantern_lit(e: WorldEntity, lit: bool) -> void:
	e.state["lit"] = lit
	refresh_entity_visual(e)
	if day_night and day_night.has_method("set_lamp") and e.node:
		day_night.set_lamp(e.node.global_transform * Vector3(0.25, 0.885, 0.0), lit)


## Met à jour l'aspect d'un objet selon son état.
func refresh_entity_visual(e: WorldEntity) -> void:
	if e == null or e.node == null or not is_instance_valid(e.node):
		return
	var now := SimClock.world_time
	if e.kind in FLOWER_KINDS:
		var mi := _mesh_of(e, "Flower")
		if mi:
			mi.mesh = PropMeshes.flower(e.kind, e.variant, float(e.state.get("bloom", 1.0)))
	elif e.kind == "bush_blue" or e.kind == "bush_red":
		var mi := _mesh_of(e, "Mesh")
		if mi:
			var mx := maxf(float(e.prop("berries_max", 8)), 1.0)
			var dots := Palette.BERRY_BLUE if e.kind == "bush_blue" else Palette.BERRY_RED
			var shown := int(ceil(14.0 * clampf(float(e.state.get("berries", 0)), 0.0, mx) / mx))
			mi.mesh = PropMeshes.bush(e.variant, Palette.LEAF_DARK, Palette.LEAF, dots, shown)
	elif e.kind == "apple_tree":
		var fr := e.node.get_node_or_null("Crown/Fruits") as MeshInstance3D
		if fr:
			var n := int(e.state.get("fruits", 0))
			fr.mesh = PropMeshes.tree_apples(n, float(fr.get_meta("top", 3.0)))
			fr.visible = n > 0
	elif e.prop("light_toggle", false):
		var core := _mesh_of(e, "Core")
		if core and core.material_override is ShaderMaterial:
			var lit := bool(e.state.get("lit", false))
			var m := core.material_override as ShaderMaterial
			m.set_shader_parameter("emission", Vector4(Palette.BUTTER.r, Palette.BUTTER.g, Palette.BUTTER.b, 0.3 if lit else 0.0))
			m.set_shader_parameter("night_glow", 0.85 if lit else 0.0)
	elif e.prop("glow_touch", false):
		var mm := _mesh_of(e, "Mushroom")
		if mm and mm.material_override is ShaderMaterial:
			var on := float(e.state.get("glow_until", 0.0)) > now
			var m := mm.material_override as ShaderMaterial
			m.set_shader_parameter("emission", Vector4(0.66, 0.83, 1.0, 0.55 if on else 0.0))
			m.set_shader_parameter("night_glow", 1.1 if on else 0.55)
	elif e.prop("scatter", false):
		var mi := _mesh_of(e, "Leaves")
		if mi:
			var scattered := float(e.state.get("scattered_until", 0.0)) > now
			var target := Vector3(1.4, 0.28, 1.4) if scattered else Vector3.ONE
			if not mi.scale.is_equal_approx(target):
				var tw := _new_tween(e.key, "leaves")
				tw.tween_property(mi, "scale", target, 0.3 if scattered else 1.2).set_trans(Tween.TRANS_SINE)


func _mesh_of(e: WorldEntity, node_name: String) -> MeshInstance3D:
	if e.node == null or not is_instance_valid(e.node):
		return null
	return e.node.get_node_or_null(node_name) as MeshInstance3D


func _new_tween(key: String, role: String) -> Tween:
	var id := key + "/" + role
	var old: Tween = _tweens.get(id)
	if old and old.is_valid():
		old.kill()
	var tw := create_tween()
	_tweens[id] = tw
	return tw


## Un être vivant s'enfuit (délégué à AmbientLife ; repli : petit bond qui s'éloigne).
func frog_flee(e: WorldEntity, from_pos: Vector3) -> void:
	if ambient and ambient.has_method("flee"):
		await ambient.flee(e, from_pos)
		return
	if e == null or e.node == null or not e.node.is_inside_tree():
		return
	var p := e.node.global_position
	var dir := MathX.flat(p - from_pos).normalized()
	if dir.length_squared() < 0.01:
		dir = Vector3(0, 0, -1)
	var dest := p + dir * 1.3
	dest.y = maxf(height_at(dest.x, dest.z), WorldLayout.WATER_LEVEL)
	var tw := create_tween()
	tw.tween_property(e.node, "global_position", dest, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await tw.finished


## Fait apparaître un objet pendant la vie (pomme tombée, pomme de pin...).
func spawn_entity(kind: String, pos: Vector3) -> WorldEntity:
	_created += 1
	var key := "%s_c%d" % [kind, _created]
	var e := EntityFactory.create(kind, _created % 7, key)
	if e == null:
		return null
	e.spawned = true
	e.home_position = pos
	e.state["born"] = SimClock.world_time
	e.node.position = pos
	e.node.rotation.y = fposmod(_created * 2.39996, TAU)
	_entity_root.add_child(e.node)
	register_entity(e)
	_apply_visibility(e)
	entity_spawned.emit(key)
	return e


## Un objet est consommé (mangé) : il disparaît du monde.
func consume_entity(e: WorldEntity) -> void:
	if e == null or not e.present:
		return
	e.state.erase("held")
	e.state["consumed_at"] = SimClock.world_time
	_set_present(e, false)
	entity_removed.emit(e.key)


func _set_present(e: WorldEntity, on: bool) -> void:
	e.present = on
	if on:
		e.state.erase("removed_at")
	elif e.spawned:
		e.state["removed_at"] = SimClock.world_time
	var n := e.node
	if n == null or not is_instance_valid(n):
		return
	n.visible = on
	var body := n as CollisionObject3D
	if body:
		if not on:
			if not body.has_meta("layer"):
				body.set_meta("layer", body.collision_layer)
				body.set_meta("mask", body.collision_mask)
			body.collision_layer = 0
			body.collision_mask = 0
		elif body.has_meta("layer"):
			body.collision_layer = int(body.get_meta("layer"))
			body.collision_mask = int(body.get_meta("mask"))
	var rb := n as RigidBody3D
	if rb:
		rb.freeze = not on
		if on:
			rb.sleeping = false


func _apply_visibility(e: WorldEntity) -> void:
	var r := MEDIUM_RANGE
	if e.kind in TREE_KINDS or e.kind == "nest" or e.kind == "bridge":
		r = 0.0
	elif e.radius < 0.2 and e.top_height < 0.5:
		r = SMALL_RANGE
	for gi in e.node.find_children("*", "GeometryInstance3D", true, false):
		(gi as GeometryInstance3D).visibility_range_end = r


# =============================================================================================
# Boucle : eau, ombres, nuages, repousse
# =============================================================================================

func _process(delta: float) -> void:
	if not _built:
		return
	if sounds and not sounds.ready:
		sounds.poll()
	if _ripples_active:
		var any := false
		for i in _ripples.size():
			var r := _ripples[i]
			if r.w > 0.0 and r.z >= 0.0:
				r.z += delta
				if r.z > 3.0:
					r = Vector4(0, 0, -1, 0)
				else:
					any = true
				_ripples[i] = r
		_ripples_active = any
		_push_ripples()
	_update_shadows()
	for cl in _clouds:
		cl.position.x += delta * 0.35
		if cl.position.x > 80.0:
			cl.position.x = -80.0
	var now := SimClock.world_time
	if now < _last_update - 1.0:
		_last_update = now
	if now - _last_update >= UPDATE_PERIOD:
		update_world(now)


func _update_shadows() -> void:
	if _shadow_mm == null:
		return
	var n := 0
	for e in _dynamic:
		if n >= MAX_SHADOWS:
			break
		if not e.present or e.node == null or not is_instance_valid(e.node) or not e.node.is_visible_in_tree():
			continue
		var p := e.node.global_position
		var cache: Vector4 = _shadow_cache.get(e.key, Vector4(INF, 0, 0, 0))
		var ground: float = cache.w
		if absf(cache.x - p.x) + absf(cache.y - p.y) + absf(cache.z - p.z) > 0.01:
			ground = _surface_below(p)
			_shadow_cache[e.key] = Vector4(p.x, p.y, p.z, ground)
		var above := p.y - ground
		if above > 4.0 or above < -0.3:
			continue
		var s := maxf(e.radius, 0.05) * 2.6 * (1.0 - clampf(above / 4.0, 0.0, 0.6))
		_shadow_mm.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(s, 1.0, s)), Vector3(p.x, ground + 0.02, p.z)))
		n += 1
	_shadow_mm.visible_instance_count = n


## Hauteur de la surface sous un point : décor statique (table, plancher...), sol ou eau.
func _surface_below(p: Vector3) -> float:
	var g := terrain.height_at(p.x, p.z)
	var hit := raycast(p + Vector3(0, 0.05, 0), Vector3(p.x, g - 0.05, p.z), EntityFactory.LAYER_STATIC)
	if not hit.is_empty():
		g = maxf(g, float(hit["position"].y))
	return maxf(g, WorldLayout.WATER_LEVEL) if terrain.water_depth_at(p.x, p.z) > 0.0 and g < WorldLayout.WATER_LEVEL else g


func _make_water_info(e: WorldEntity) -> Dictionary:
	var offset := Vector3.ZERO
	var half := maxf(e.radius, 0.03)
	for ch in e.node.get_children():
		var cs := ch as CollisionShape3D
		if cs == null or cs.shape == null:
			continue
		offset = cs.position
		if cs.shape is SphereShape3D:
			half = (cs.shape as SphereShape3D).radius
		elif cs.shape is CylinderShape3D:
			half = (cs.shape as CylinderShape3D).height * 0.5
		elif cs.shape is BoxShape3D:
			half = (cs.shape as BoxShape3D).size.y * 0.5
		elif cs.shape is CapsuleShape3D:
			half = (cs.shape as CapsuleShape3D).radius
		break
	var info := {"offset": offset, "half": half, "in_water": false}
	if e.node.is_inside_tree():
		var c := e.node.global_transform * offset
		info["in_water"] = terrain.water_depth_at(c.x, c.z) > 0.04 and c.y - half < WorldLayout.WATER_LEVEL
	return info


## Physique de l'eau des objets mobiles : poussée, traînée, courant, éclaboussures.
func _physics_process(delta: float) -> void:
	if not _built:
		return
	for e in _dynamic:
		if not e.present or not e.movable:
			continue
		var rb := e.node as RigidBody3D
		if rb == null or not is_instance_valid(rb) or rb.freeze or not rb.is_inside_tree() or bool(e.state.get("held", false)):
			continue
		if rb.sleeping:
			continue
		var info: Dictionary = _water_info.get(e.key, {})
		if info.is_empty():
			info = _make_water_info(e)
			_water_info[e.key] = info
		var half: float = info["half"]
		var c: Vector3 = rb.global_transform * (info["offset"] as Vector3)
		var floor_h := terrain.height_at(c.x, c.z)
		# Récupération : sorti du monde ou passé sous le sol.
		if absf(c.x) > WorldLayout.HALF - 4.0 or absf(c.z) > WorldLayout.HALF - 4.0 or c.y < -8.0 or c.y < floor_h - 0.7:
			_recover(e, e.home_position)
			continue
		var depth := WorldLayout.WATER_LEVEL - floor_h
		var sub := 0.0
		if depth > 0.0:
			sub = clampf((WorldLayout.WATER_LEVEL - (c.y - half)) / (2.0 * half), 0.0, 1.0)
		var was_in: bool = info["in_water"]
		if not was_in and sub > 0.2 and depth > 0.04:
			info["in_water"] = true
			_on_enter_water(e, c, rb)
		elif was_in and (depth <= 0.0 or c.y - half > WorldLayout.WATER_LEVEL + 0.06):
			info["in_water"] = false
		if sub <= 0.0:
			continue
		var m := rb.mass
		var buoy := float(e.prop("buoyancy", 0.0))
		var flow := water_flow(c) if buoy >= 0.5 else Vector3.ZERO
		var rel := flow - rb.linear_velocity
		rb.apply_central_force(Vector3.UP * m * _gravity * sub * buoy * 2.0)
		rb.apply_central_force(Vector3(rel.x * 2.5, rel.y * 6.0, rel.z * 2.5) * m * sub)
		rb.angular_velocity = rb.angular_velocity * exp(-3.0 * sub * delta)
		# Objet coulé en eau profonde (hors d'atteinte) : rapporté plus tard par update_world.
		if sub > 0.98 and depth > WorldLayout.DEEP_DEPTH and rb.linear_velocity.length() < 0.2:
			if not e.state.has("sunk_at"):
				e.state["sunk_at"] = SimClock.world_time
		elif e.state.has("sunk_at") and (depth < WorldLayout.DEEP_DEPTH or sub < 0.9):
			e.state.erase("sunk_at")


## Vitesse de l'eau en un point : courant du ruisseau vers l'aval, lente dérive dans l'étang.
func water_flow(p: Vector3) -> Vector3:
	var q := Vector2(p.x, p.z)
	var best := INF
	var tan := Vector2.ZERO
	var nrm := Vector2.ZERO
	for i in WorldLayout.STREAM.size() - 1:
		var a: Vector2 = WorldLayout.STREAM[i]
		var b: Vector2 = WorldLayout.STREAM[i + 1]
		var ab := b - a
		var t := clampf((q - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var d := q.distance_to(a + ab * t)
		if d < best:
			best = d
			tan = ab.normalized()
			nrm = (q - (a + ab * t)) / maxf(d, 1e-4)
	var reach := WorldLayout.STREAM_HALF_WIDTH + 1.2
	if best < reach and WorldLayout.pond_norm(q) > 1.05:
		var k := 1.0 - WorldLayout.smooth01(best / reach) * 0.6
		var v := tan * STREAM_SPEED * k - nrm * 0.12 * (best / reach)
		return Vector3(v.x, 0.0, v.y)
	if WorldLayout.pond_norm(q) < 1.25:
		var rel := (q - WorldLayout.POND) / WorldLayout.POND_RADII
		var swirl := Vector2(-rel.y, rel.x).normalized() * POND_DRIFT
		var outward := rel.normalized() * POND_DRIFT * 0.5
		var v2 := swirl + outward
		return Vector3(v2.x, 0.0, v2.y)
	return Vector3.ZERO


func _stream_tangent(p: Vector2) -> Vector2:
	var f := water_flow(Vector3(p.x, 0.0, p.y))
	var t := Vector2(f.x, f.z)
	return t.normalized() if t.length_squared() > 1e-6 else Vector2(0, 1)


func _on_enter_water(e: WorldEntity, c: Vector3, rb: RigidBody3D) -> void:
	var v := rb.linear_velocity
	var buoy := float(e.prop("buoyancy", 0.0))
	var speed := maxf(-v.y, 0.0) + MathX.flat(v).length() * 0.3
	var strength := clampf(speed * 0.4 * sqrt(maxf(rb.mass, 0.03) / 0.25), 0.12, 1.0)
	var snd := "splash"
	if strength < 0.55:
		snd = "plop" if buoy < 0.5 and e.radius < 0.08 else "splash_small"
	var at := Vector3(c.x, WorldLayout.WATER_LEVEL, c.z)
	play_sound(snd, at, strength)
	add_ripple(c.x, c.z, strength)
	Events.splash.emit(at, strength)
	if fx and fx.has_method("splash"):
		fx.splash(at, strength)
	e.state["wet_at"] = SimClock.world_time
	entity_splashed.emit(e.key)


func _recover(e: WorldEntity, to: Vector3) -> void:
	var rb := e.node as RigidBody3D
	if rb == null:
		return
	var p := to
	p.y = maxf(p.y, terrain.height_at(p.x, p.z)) + 0.12
	rb.global_transform = Transform3D(Basis.IDENTITY, p)
	rb.linear_velocity = Vector3.ZERO
	rb.angular_velocity = Vector3.ZERO
	rb.sleeping = false
	e.state.erase("sunk_at")
	var info: Dictionary = _water_info.get(e.key, {})
	if not info.is_empty():
		info["in_water"] = terrain.water_depth_at(p.x, p.z) > 0.04


## Point sec le plus proche (rivage) d'une position dans l'eau.
func _shore_point(p: Vector2) -> Vector2:
	for k in range(1, 61):
		var r := k * 0.5
		for i in 24:
			var a := TAU * i / 24.0
			var q := p + Vector2(cos(a), sin(a)) * r
			if absf(q.x) > WALL - 3.0 or absf(q.y) > WALL - 3.0:
				continue
			if terrain.height_at(q.x, q.y) > WorldLayout.WATER_LEVEL + 0.06 and not terrain.is_water(q.x, q.y):
				var g := terrain.ground_at(q.x, q.y)
				if g != WorldLayout.Ground.ROCK and g != WorldLayout.Ground.WOOD:
					return q
	return Vector2(WorldLayout.HOME.x, WorldLayout.HOME.y - 3.0)


# =============================================================================================
# Vie du monde (repousse déterministe)
# =============================================================================================

## Repousse déterministe : chaque taux est calculé à partir d'horodatages de e.state, donc un
## seul appel après une longue absence donne le même résultat que des appels réguliers.
func update_world(now: float) -> void:
	_last_update = now
	var purge: Array[String] = []
	for key in entities.keys():
		var e: WorldEntity = entities[key]
		if bool(e.prop("alive", false)):
			continue
		var changed := false
		if e.present:
			if e.kind in FLOWER_KINDS:
				changed = _update_bloom(e, now)
			if e.state.has("berries"):
				var fast := 1.5 * HOUR
				changed = _regrow(e, now, "berries", int(e.prop("berries_max", 8)), 3.0 * HOUR, fast) or changed
			if e.kind == "apple_tree":
				changed = _regrow(e, now, "fruits", int(e.prop("fruits_max", 4)), 8.0 * HOUR, 8.0 * HOUR) or changed
			if e.kind == "pine":
				_regrow(e, now, "cones", int(e.prop("cones_max", 2)), 12.0 * HOUR, 12.0 * HOUR)
			if e.state.has("scattered_until") and now >= float(e.state["scattered_until"]):
				e.state.erase("scattered_until")
				changed = true
			if e.state.has("glow_until") and now >= float(e.state["glow_until"]):
				e.state.erase("glow_until")
				changed = true
			if e.spawned and e.kind == "apple" and not bool(e.state.get("held", false)) and now - float(e.state.get("born", now)) > 2.0 * DAY:
				_set_present(e, false)   # pomme pourrie : elle disparaît
				entity_removed.emit(e.key)
				continue
			if e.state.has("sunk_at") and now - float(e.state["sunk_at"]) > 6.0 * HOUR:
				if e.spawned:
					_set_present(e, false)
					entity_removed.emit(e.key)
					continue
				var shore := _shore_point(Vector2(e.position().x, e.position().z))
				_recover(e, Vector3(shore.x, terrain.height_at(shore.x, shore.y), shore.y))
		else:
			if not e.spawned and e.prop("grows", false) and e.state.has("consumed_at") and now - float(e.state["consumed_at"]) > 2.0 * DAY:
				e.state.erase("consumed_at")
				_set_present(e, true)
				entity_spawned.emit(e.key)
				changed = true
			elif e.spawned and now - float(e.state.get("removed_at", now)) > 3.0 * DAY:
				purge.append(key)
		if changed:
			refresh_entity_visual(e)
	for key in purge:
		var e: WorldEntity = entities[key]
		entities.erase(key)
		_dynamic.erase(e)
		_water_info.erase(key)
		_shadow_cache.erase(key)
		if e.node and is_instance_valid(e.node):
			e.node.queue_free()
		e.node = null


## Floraison : le pissenlit soufflé repousse à regrow_at ; une fleur arrosée (bloom > 1)
## redescend linéairement vers 1 en un jour.
func _update_bloom(e: WorldEntity, now: float) -> bool:
	var bloom := float(e.state.get("bloom", 1.0))
	var before := snappedf(bloom, 0.1)
	if e.state.has("regrow_at"):
		if now >= float(e.state["regrow_at"]):
			e.state.erase("regrow_at")
			bloom = maxf(bloom, 1.0)
	if e.state.has("bloom_peak"):
		var peak := float(e.state["bloom_peak"])
		var w := float(e.state.get("watered_at", now))
		if peak > 1.0 and not e.state.has("regrow_at"):
			bloom = 1.0 + (peak - 1.0) * maxf(0.0, 1.0 - (now - w) / DAY)
			if bloom <= 1.0005:
				bloom = 1.0
				e.state.erase("bloom_peak")
		elif peak <= 1.0:
			e.state.erase("bloom_peak")
	e.state["bloom"] = bloom
	return snappedf(bloom, 0.1) != before


## Repousse d'un compteur (baies, pommes, pommes de pin) : progression intégrée dans le
## temps (rapide pendant le jour qui suit un arrosage), indépendante du rythme des appels.
func _regrow(e: WorldEntity, now: float, field: String, max_n: int, slow: float, fast: float) -> bool:
	var tk := field + "_t"
	var pk := field + "_p"
	var n := int(e.state.get(field, 0))
	if not e.state.has(tk):
		e.state[tk] = now
		e.state[pk] = 0.0
		return false
	var t0 := float(e.state[tk])
	if n >= max_n:
		e.state[tk] = now
		e.state[pk] = 0.0
		return false
	if now <= t0:
		return false
	var span := now - t0
	var quick := 0.0
	if e.state.has("watered_at"):
		var w := float(e.state["watered_at"])
		quick = maxf(0.0, minf(now, w + DAY) - maxf(t0, w))
	var prog := float(e.state.get(pk, 0.0)) + quick / fast + (span - quick) / slow
	var add := int(floor(prog + 1e-9))
	prog -= add
	e.state[tk] = now
	if add > 0:
		n = mini(max_n, n + add)
		e.state[field] = n
		if n >= max_n:
			prog = 0.0
	e.state[pk] = prog
	return add > 0


# =============================================================================================
# Persistance
# =============================================================================================

## État du monde (JSON-compatible) : version, compteur de créations, états, positions et
## rotations des objets mobiles, présence ; les objets créés pendant la vie sont recréés.
func to_save() -> Dictionary:
	var ents := {}
	for key in entities:
		var e: WorldEntity = entities[key]
		if bool(e.prop("alive", false)):
			continue   # les êtres vivants sont sauvegardés par AmbientLife
		var d := e.to_save()
		d["state"] = e.state.duplicate(true)
		if not e.movable:
			d.erase("pos")
		ents[key] = d
	var out := {"version": SAVE_VERSION, "created": _created, "entities": ents}
	if ambient and ambient.has_method("to_save"):
		out["ambient"] = ambient.to_save()
	return out


func from_save(d: Dictionary) -> void:
	if d.is_empty():
		return
	if int(d.get("version", 0)) > SAVE_VERSION:
		Log.warn("world", "sauvegarde du monde plus récente (v%s) : lecture au mieux" % str(d.get("version")))
	_created = maxi(_created, int(d.get("created", 0)))
	var ents = d.get("entities", {})
	if ents is Dictionary:
		for key in ents:
			var sd = ents[key]
			if not (sd is Dictionary):
				continue
			var e: WorldEntity = entities.get(str(key))
			if e == null:
				if bool(sd.get("spawned", false)) and str(sd.get("kind", "")) != "":
					e = _recreate(str(key), sd)
				if e == null:
					continue   # clé inconnue : ignorée
			_apply_saved(e, sd)
	if ambient and ambient.has_method("from_save") and d.get("ambient") is Dictionary:
		ambient.from_save(d["ambient"])


func _recreate(key: String, sd: Dictionary) -> WorldEntity:
	var e := EntityFactory.create(str(sd["kind"]), int(sd.get("variant", 0)), key)
	if e == null:
		return null
	e.spawned = true
	var pos := _vec3(sd.get("pos"), Vector3.ZERO)
	e.home_position = _vec3(sd.get("home"), pos)
	e.node.position = pos
	_entity_root.add_child(e.node)
	register_entity(e)
	_apply_visibility(e)
	return e


func _apply_saved(e: WorldEntity, sd: Dictionary) -> void:
	var st = sd.get("state")
	if st is Dictionary:
		e.state = st.duplicate(true)
		e.state.erase("held")
	if e.movable and e.node is RigidBody3D and sd.has("pos"):
		var rb := e.node as RigidBody3D
		var basis := rb.global_basis
		var r = sd.get("rot")
		if r is Array and r.size() == 4:
			basis = Basis(Quaternion(float(r[0]), float(r[1]), float(r[2]), float(r[3])).normalized())
		rb.global_transform = Transform3D(basis, _vec3(sd["pos"], rb.global_position))
		rb.linear_velocity = Vector3.ZERO
		rb.angular_velocity = Vector3.ZERO
		_water_info[e.key] = _make_water_info(e)
		_shadow_cache.erase(e.key)
	var present := bool(sd.get("present", true))
	if present != e.present:
		_set_present(e, present)
	refresh_entity_visual(e)
	if e.prop("light_toggle", false):
		set_lantern_lit(e, bool(e.state.get("lit", true)))


static func _vec3(v, fallback: Vector3) -> Vector3:
	if v is Array and v.size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	if v is Vector3:
		return v
	return fallback
