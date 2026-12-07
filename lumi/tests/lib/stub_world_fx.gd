extends Node3D
## Faux monde minimal pour tester FxLayer, AmbientLife, DayNight et Ambience sans World.
## Utilise le vrai Terrain et la vraie banque de sons ; n'offre que les membres du contrat
## dont ces sous-systèmes dépendent (terrain, sounds, register_entity, entities_near,
## play_sound, add_ripple, night()).

var terrain: Terrain
var sounds: SoundBank
var entities := {}
var fx = null
var day_night = null
var night_value := -1.0          ## ≥ 0 : nuit forcée ; sinon celle de day_night (ou 0)
var played: Array = []           ## [sorte, position, intensité]
var ripples: Array = []          ## [x, z, force]


## Génère le terrain (et ses nœuds si `with_nodes`) ; lance la génération des sons.
func build(with_nodes := false, with_sounds := true) -> void:
	terrain = Terrain.new()
	terrain.name = "Terrain"
	terrain.generate()
	if with_nodes:
		terrain.build_nodes()
	add_child(terrain)
	sounds = SoundBank.new()
	if with_sounds:
		sounds.generate_async()


## Ajoute une entité fabriquée par EntityFactory (fleurs, arbres) posée sur le sol.
func add_prop(kind: String, x: float, z: float, variant := 0) -> WorldEntity:
	var e := EntityFactory.create(kind, variant)
	e.key = "%s_%d" % [kind, entities.size()]
	add_child(e.node)
	e.node.global_position = Vector3(x, terrain.height_at(x, z), z)
	e.home_position = e.node.global_position
	register_entity(e)
	return e


func register_entity(e: WorldEntity) -> void:
	entities[e.key] = e


func entities_near(pos: Vector3, radius: float) -> Array[WorldEntity]:
	var out: Array[WorldEntity] = []
	for e in entities.values():
		if not e.present:
			continue
		var p: Vector3 = e.position()
		if Vector2(p.x - pos.x, p.z - pos.z).length() - e.radius <= radius:
			out.append(e)
	return out


func play_sound(kind: String, pos: Vector3, loudness: float) -> void:
	played.append([kind, pos, loudness])


func add_ripple(x: float, z: float, strength: float) -> void:
	ripples.append([x, z, strength])


func night() -> float:
	if night_value >= 0.0:
		return night_value
	if day_night != null:
		return float(day_night.night)
	return 0.0


func height_at(x: float, z: float) -> float:
	return terrain.height_at(x, z)
