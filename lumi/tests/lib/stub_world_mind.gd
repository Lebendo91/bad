class_name StubWorldMind
extends Node3D
## Faux monde pour tester l'esprit sans dépendre de World : vrai Terrain généré, quelques
## WorldEntity fabriquées par EntityFactory, occulteurs statiques (couche 1), même contrat de
## requêtes que World (entities_near, raycast, height_at, ground_at, water_depth_at, night).

var terrain: Terrain
var entities := {}
var night_value := 0.0


func build_world() -> void:
	terrain = Terrain.new()
	terrain.name = "Terrain"
	terrain.generate()
	add_child(terrain)
	terrain.build_nodes()


## Ajoute une entité posée au sol en (x, z). Les corps mobiles sont figés (déterminisme).
func add_entity(kind: String, key: String, x: float, z: float, variant := 0) -> WorldEntity:
	var e := EntityFactory.create(kind, variant, key)
	e.key = key
	add_child(e.node)
	var y := terrain.height_at(x, z)
	if e.node is RigidBody3D:
		(e.node as RigidBody3D).freeze = true
		y += e.radius
	e.node.global_position = Vector3(x, y, z)
	e.node.set_meta("entity_key", key)
	e.home_position = e.node.global_position
	entities[key] = e
	return e


## Mur statique (couche 1) de taille `size`, posé sur le sol en (x, z).
func add_wall(x: float, z: float, size: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	b.add_child(cs)
	add_child(b)
	b.global_position = Vector3(x, terrain.height_at(x, z) + size.y * 0.5, z)
	return b


func move_entity(key: String, x: float, z: float) -> void:
	var e: WorldEntity = entities[key]
	var y := terrain.height_at(x, z) + (e.radius if e.node is RigidBody3D else 0.0)
	e.node.global_position = Vector3(x, y, z)


func entities_near(pos: Vector3, radius: float) -> Array[WorldEntity]:
	var out: Array[WorldEntity] = []
	for e in entities.values():
		var p: Vector3 = e.position()
		if e.present and Vector2(p.x - pos.x, p.z - pos.z).length() - e.radius <= radius:
			out.append(e)
	return out


func entity_by_key(key: String) -> WorldEntity:
	return entities.get(key)


func raycast(from: Vector3, to: Vector3, mask := 1 | 2) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	return get_world_3d().direct_space_state.intersect_ray(q)


func height_at(x: float, z: float) -> float:
	return terrain.height_at(x, z)


func ground_at(x: float, z: float) -> int:
	return terrain.ground_at(x, z)


func water_depth_at(x: float, z: float) -> float:
	return terrain.water_depth_at(x, z)


func night() -> float:
	return night_value


func play_sound(kind: String, pos: Vector3, loudness: float) -> void:
	get_tree().root.get_node("Events").world_sound.emit(pos, loudness, kind)


## Faux corps : position, orientation, proprioception et signaux du contrat Creature.
class FakeBody extends Node3D:
	signal bumped(key: String, impulse: float)
	signal blocked(pos: Vector3, reason: String)
	signal fell_in_water()
	signal jump_finished(result: Dictionary)
	signal stepped(ground: int)

	var world: StubWorldMind
	var pose := "stand"
	var ground_override := -1

	func place(x: float, z: float, facing: Vector3) -> void:
		global_position = Vector3(x, world.height_at(x, z), z)
		global_basis = Basis.looking_at(Vector3(facing.x, 0.0, facing.z).normalized(), Vector3.UP)

	func get_proprio() -> Dictionary:
		var p := global_position
		var wd := world.water_depth_at(p.x, p.z)
		var g := ground_override if ground_override >= 0 else world.ground_at(p.x, p.z)
		return {"pos": p, "vel": Vector3.ZERO, "on_floor": true, "in_water": wd > 0.02, "water_depth": wd,
			"wet": 0.0, "ground": g, "holding": "", "pose": pose, "stuck": false}
