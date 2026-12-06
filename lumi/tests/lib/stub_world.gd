class_name StubWorld
extends Node3D
## Faux monde pour les tests du corps et de la caméra (contrat §2, partie utile) :
## vrai Terrain généré, vraies WorldRules, objets créés par EntityFactory ; les effets
## visuels et sonores sont vides mais comptés (`calls`) pour les vérifications.
##
## Dans un script de test, charger ce fichier par load() : Terrain et WorldRules dépendent
## d'autoloads absents au moment où le script principal est compilé.

signal entity_splashed(key: String)
signal entity_spawned(key: String)
signal entity_removed(key: String)

var terrain: Terrain
var rules: WorldRules
var sounds = null
var fx = null
var ambient = null
var day_night = null
var entities := {}
var calls := {}            ## nom de méthode -> nombre d'appels
var camera_position := Vector3.INF
var _count := 0


func build(_quality: Dictionary = {}) -> void:
	terrain = Terrain.new()
	terrain.name = "Terrain"
	terrain.generate()
	terrain.build_nodes()
	add_child(terrain)
	rules = WorldRules.new(self)


## Ajoute un objet du monde (clé fixée ou automatique), posé à `pos`.
func add_entity(kind: String, pos: Vector3, key := "", variant := 0) -> WorldEntity:
	var e := EntityFactory.create(kind, variant)
	_count += 1
	e.key = key if key != "" else "%s_%d" % [kind, _count]
	e.node.set_meta("entity_key", e.key)
	add_child(e.node)
	e.node.global_position = pos
	e.home_position = pos
	entities[e.key] = e
	return e


func _note(m: String) -> void:
	calls[m] = int(calls.get(m, 0)) + 1


func count(m: String) -> int:
	return int(calls.get(m, 0))


# --- Requêtes ------------------------------------------------------------------------------------

func entities_near(pos: Vector3, radius: float) -> Array[WorldEntity]:
	var res: Array[WorldEntity] = []
	for k in entities:
		var e: WorldEntity = entities[k]
		if e.present and MathX.flat_dist(e.position(), pos) <= radius + e.radius:
			res.append(e)
	return res


func entity_by_key(key: String) -> WorldEntity:
	return entities.get(key)


func entity_of_collider(o: Object) -> WorldEntity:
	var n := o as Node
	while n != null:
		if n.has_meta("entity_key"):
			return entities.get(str(n.get_meta("entity_key")))
		n = n.get_parent()
	return null


func raycast(from: Vector3, to: Vector3, mask := 1 | 2) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	return get_world_3d().direct_space_state.intersect_ray(q)


func height_at(x: float, z: float) -> float:
	return terrain.height_at(x, z)


func ground_at(x: float, z: float) -> int:
	return terrain.ground_at(x, z)


func water_depth_at(x: float, z: float) -> float:
	return terrain.water_depth_at(x, z)


func near_water(pos: Vector3, radius: float) -> bool:
	for i in 9:
		var a := TAU * i / 8.0
		var r := radius if i > 0 else 0.0
		if terrain.water_depth_at(pos.x + cos(a) * r, pos.z + sin(a) * r) > 0.02:
			return true
	return false


func spawn_point() -> Vector3:
	return Vector3(0.0, terrain.height_at(0.0, 8.0), 8.0)


func walkable_bounds() -> Rect2:
	return Rect2(-56.0, -56.0, 112.0, 112.0)


func night() -> float:
	return 0.0


# --- Effets (vides, comptés) -----------------------------------------------------------------------

func play_sound(_kind: String, _pos: Vector3, _loudness: float) -> void:
	_note("play_sound")


func add_ripple(_x: float, _z: float, _strength: float) -> void:
	_note("add_ripple")


func footstep(_pos: Vector3, _ground: int, _loudness: float) -> void:
	_note("footstep")


func puff(_pos: Vector3, _color: Color, _count_ := 8) -> void:
	_note("puff")


func sparkle(_pos: Vector3) -> void:
	_note("sparkle")


func scatter_leaves(_e: WorldEntity) -> void:
	_note("scatter_leaves")


func shake_visual(_e: WorldEntity, _strength: float) -> void:
	_note("shake_visual")


func pour_visual(_actor: Node3D, _target: WorldEntity) -> void:
	_note("pour_visual")


func set_lantern_lit(_e: WorldEntity, _lit: bool) -> void:
	_note("set_lantern_lit")


func refresh_entity_visual(_e: WorldEntity) -> void:
	_note("refresh_entity_visual")


func frog_flee(_e: WorldEntity, _from_pos: Vector3) -> void:
	_note("frog_flee")
	await get_tree().create_timer(0.1, false, true).timeout


func spawn_entity(kind: String, pos: Vector3) -> WorldEntity:
	var e := add_entity(kind, pos)
	e.spawned = true
	entity_spawned.emit(e.key)
	return e


func consume_entity(e: WorldEntity) -> void:
	e.present = false
	if e.node:
		e.node.visible = false
	entity_removed.emit(e.key)


func register_entity(e: WorldEntity) -> void:
	entities[e.key] = e


func set_camera_position(p: Vector3, _target := Vector3.INF) -> void:
	camera_position = p
	_note("set_camera_position")
