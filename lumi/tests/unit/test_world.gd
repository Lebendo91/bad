extends LumiTest
## Monde : construction, déterminisme, contenu des zones, collisions, eau, règles,
## persistance et repousse.
##
## world.gd est chargé à l'exécution (load) : en mode -s, les scripts référencés
## statiquement sont compilés avant l'enregistrement des autoloads (Log, SimClock...).

# Indices du vecteur d'effets (WorldRules.Fx).
const MOVED := 0
const LIGHT := 2
const TASTE := 4
const NUTRITION := 5
const ACHIEVED := 9

var W: Script


class FakeActor extends Node3D:
	var held = null

	func hold(e) -> void:
		held = e
		e.state["held"] = true

	func release_held(_v: Vector3) -> void:
		if held:
			held.state.erase("held")
		held = null


func _new_world(q: Dictionary) -> Node3D:
	var w = W.new()
	root.add_child(w)
	w.build(q)
	return w


func _drop_world(w: Node3D) -> void:
	root.remove_child(w)
	w.free()


func _signature(w) -> String:
	var keys: Array = w.entities.keys()
	keys.sort()
	var parts := PackedStringArray()
	for k in keys:
		var p: Vector3 = w.entities[k].home_position
		parts.append("%s@%.3f,%.3f,%.3f" % [k, p.x, p.y, p.z])
	return ",".join(parts)


func _count(w, kinds: Array, zone := "") -> int:
	var n := 0
	for e in w.entities.values():
		if e.kind in kinds and (zone == "" or WorldLayout.zone_name(e.home_position.x, e.home_position.z) == zone):
			n += 1
	return n


func run() -> void:
	W = load("res://src/world/world.gd")
	if not check(W != null and W.can_instantiate(), "world.gd se compile"):
		return
	# --- Construction et déterminisme ---------------------------------------------------------
	var t0 := Time.get_ticks_msec()
	var w = _new_world({"tuft_density": 0.7})
	var ms := Time.get_ticks_msec() - t0
	check(ms < 5000, "construction en %d ms (< 5 s)" % ms)
	var w2 = _new_world({"tuft_density": 0.2})
	check(_signature(w) == _signature(w2), "deux constructions : mêmes clés et mêmes positions")
	_drop_world(w2)
	# --- Contenu des zones -------------------------------------------------------------------------
	var trees := _count(w, ["tree", "pine", "birch"], "bois")
	check(trees >= 45 and trees <= 55, "bois : %d arbres (45-55)" % trees)
	var flowers := _count(w, ["daisy", "poppy", "bluebell", "tulip", "sunflower", "dandelion"], "prairie")
	check(flowers >= 20 and flowers <= 30, "prairie : %d fleurs (~25)" % flowers)
	check(_count(w, ["pebble"]) == 8 and _count(w, ["shell"]) == 5, "étang : 8 galets et 5 coquillages")
	check(_count(w, ["mushroom_red", "mushroom_brown", "mushroom_glow"], "bois") >= 12, "bois : champignons")
	check(_count(w, ["leaf_pile"]) == 3, "bois : 3 tas de feuilles")
	check(_count(w, ["stepping_stone"]) == 3 and _count(w, ["bridge"]) == 1, "ruisseau : pont et 3 pierres de gué")
	check(_count(w, ["bush_blue"], "jardin") == 2 and _count(w, ["bush_red"], "jardin") == 2 and _count(w, ["apple_tree"], "jardin") == 1, "jardin : 4 buissons à baies et un pommier")
	check(_count(w, ["big_tree"], "colline") == 1 and _count(w, ["swing"], "colline") == 1 and _count(w, ["bench"], "colline") == 1, "colline : grand arbre, balançoire, banc")
	check(_count(w, ["bed", "table", "teacup", "lantern", "chime", "nest"], "nid") == 6 and _count(w, ["ball"]) == 1, "nid : nid, lit, table, tasse, lanterne, carillon ; une balle")
	var water: MeshInstance3D = w.get_node("Water")
	check(water != null and water.mesh.get_aabb().size.x < 70.0, "eau limitée aux zones d'eau")
	# --- Collisions --------------------------------------------------------------------------------
	await physics_frames(2)
	var hit: Dictionary = w.raycast(Vector3(5, 20, -14), Vector3(5, -20, -14))
	check(not hit.is_empty() and absf(hit["position"].y - w.height_at(5, -14)) < 0.05, "rayon vertical : touche le sol")
	hit = w.raycast(Vector3(16.2, 5, -9.5), Vector3(16.2, -5, -9.5))
	var be = w.entity_of_collider(hit.get("collider")) if not hit.is_empty() else null
	check(be != null and be.kind == "bridge" and hit["position"].y > 0.25, "rayon vertical : touche le pont")
	var stone = w.entity_by_key("stepping_stone_2")
	hit = w.raycast(stone.position() + Vector3(0, 3, 0), stone.position() - Vector3(0, 3, 0))
	var se = w.entity_of_collider(hit.get("collider")) if not hit.is_empty() else null
	check(se == stone and absf(hit["position"].y - 0.25) < 0.05, "rayon vertical : touche une pierre de gué (dessus ≈ 0,25 m)")
	var sp: Vector3 = w.spawn_point()
	hit = w.raycast(sp + Vector3(0, 2.5, 0), sp - Vector3(0, 1, 0))
	var ne = w.entity_of_collider(hit.get("collider")) if not hit.is_empty() else null
	check(ne != null and ne.kind == "nest" and absf(hit["position"].y - sp.y) < 0.05, "plancher du nid sous le point de réveil (pas de collision du toit)")
	hit = w.raycast(Vector3(50, 3, 0), Vector3(62, 3, 0), 1)
	check(not hit.is_empty() and absf(hit["position"].x - 55.0) < 0.2, "mur invisible au bord du monde")
	w.set_camera_position(sp + Vector3(0, 0.6, 0))
	var roof: Node3D = w.entity_by_key("nest_1").node.get_node("Roof")
	var hidden: bool = not roof.visible
	w.set_camera_position(Vector3(0, 6, -6))
	check(hidden and roof.visible, "toit du nid masqué quand la caméra est dessous")
	# --- Eau ---------------------------------------------------------------------------------------
	var splashed := []
	w.entity_splashed.connect(func(k: String) -> void: splashed.append(k))
	var peb = w.entity_by_key("pebble_1")
	var prb: RigidBody3D = peb.node
	prb.global_transform = Transform3D(Basis.IDENTITY, Vector3(29, 0.8, 29))
	prb.linear_velocity = Vector3.ZERO
	await physics_frames(180)
	check("pebble_1" in splashed, "le galet lâché au-dessus de l'eau émet entity_splashed")
	check(prb.global_position.y < -1.0, "le galet coule (y = %.2f)" % prb.global_position.y)
	var ball = w.entity_by_key("ball_1")
	var brb: RigidBody3D = ball.node
	brb.global_transform = Transform3D(Basis.IDENTITY, Vector3(27, 0.7, 31))
	brb.linear_velocity = Vector3.ZERO
	await physics_frames(240)
	check(absf(brb.global_position.y) < 0.1, "la balle flotte (y = %.3f après 4 s)" % brb.global_position.y)
	var a: Vector2 = WorldLayout.STREAM[3]
	var b: Vector2 = WorldLayout.STREAM[4]
	var tan := (b - a).normalized()
	var start := a.lerp(b, 0.45)
	brb.global_transform = Transform3D(Basis.IDENTITY, Vector3(start.x, 0.15, start.y))
	brb.linear_velocity = Vector3.ZERO
	await physics_frames(180)
	var moved := (Vector2(brb.global_position.x, brb.global_position.z) - start).dot(tan)
	check(moved > 0.4, "un objet flottant dérive vers l'aval du ruisseau (%.2f m en 3 s)" % moved)
	# --- Règles ------------------------------------------------------------------------------------
	var actor := FakeActor.new()
	root.add_child(actor)
	var tree = w.entity_by_key("apple_tree_1")
	actor.global_position = tree.position() + Vector3(0.8, 0, 0)
	var apple_key := ""
	for i in 8:
		var r: Dictionary = await w.rules.act("shake", actor, tree)
		if "fruit_fell" in r["events"]:
			apple_key = r["spawned"][0]
			break
	var apple = w.entity_by_key(apple_key)
	check(apple != null and apple.spawned and int(tree.state["fruits"]) == 3, "secouer le pommier fait tomber une pomme")
	await physics_frames(60)
	check(apple != null and apple.position().y < tree.position().y + 0.6, "la pomme est au sol")
	var bush = w.entity_by_key("bush_blue_1")
	actor.global_position = bush.position() + Vector3(0.7, 0, 0)
	var re: Dictionary = await w.rules.act("eat", actor, bush)
	check(re["v"][NUTRITION] > 0.0 and re["v"][TASTE] > 0.0 and int(bush.state["berries"]) == 7, "manger des baies bleues : nutrition > 0, goût > 0")
	var lan = w.entity_by_key("lantern_1")
	actor.global_position = lan.position() + Vector3(0.5, 0, 0)
	var lit0 := bool(lan.state.get("lit", false))
	var r1: Dictionary = await w.rules.act("touch", actor, lan)
	var core_mat: ShaderMaterial = lan.node.get_node("Core").material_override
	var glow_off := float(core_mat.get_shader_parameter("night_glow"))
	var r2: Dictionary = await w.rules.act("touch", actor, lan)
	check(lit0 and r1["v"][LIGHT] < 0.0 and glow_off == 0.0 and bool(lan.state["lit"]) and r2["v"][LIGHT] > 0.0, "toucher la lanterne l'éteint puis la rallume")
	var boulder = w.entity_by_key("boulder_1")
	actor.global_position = boulder.position() + Vector3(1.2, 0, 0)
	var rp: Dictionary = await w.rules.act("push", actor, boulder, {"force": 1.0})
	check(rp["fail"] == "immobile", "pousser un rocher échoue (« immobile »)")
	# Être vivant farouche (repli sans AmbientLife) : il s'enfuit, on ne le mange pas.
	var keep_ambient = w.ambient
	w.ambient = null
	var frog := WorldEntity.new()
	frog.kind = "frog"
	frog.props = {"alive": true, "skittish": true, "rigid": 0.3}
	frog.node = Node3D.new()
	w.add_child(frog.node)
	frog.node.global_position = Vector3(20.0, 0.3, 31.0)
	w.register_entity(frog)
	actor.global_position = Vector3(20.5, 0.3, 31.0)
	var rf: Dictionary = await w.rules.act("pick_up", actor, frog)
	var rf2: Dictionary = await w.rules.act("eat", actor, frog)
	w.ambient = keep_ambient
	check(rf["fail"] == "s'est enfui" and "fled" in rf["events"] and rf["v"][MOVED] == 1.0 and rf["v"][ACHIEVED] == 0.0 and rf2["fail"] == "vivant", "un être vivant farouche s'enfuit et ne se mange pas")
	# --- Persistance -------------------------------------------------------------------------------
	w.set_lantern_lit(lan, false)
	var mush = w.entity_by_key("mushroom_brown_1")
	w.consume_entity(mush)
	var ball_pos: Vector3 = brb.global_position
	var parsed = JSON.parse_string(JSON.stringify(w.to_save()))
	check(parsed is Dictionary and int(parsed["version"]) >= 1, "sauvegarde JSON-compatible")
	parsed["entities"]["inconnu_99"] = {"present": true, "state": {}}
	actor.queue_free()
	_drop_world(w)
	var w3 = _new_world({"tuft_density": 0.0})
	w3.from_save(parsed)
	check(int(w3.entity_by_key("bush_blue_1").state["berries"]) == 7, "restauré : baies mangées")
	check(not bool(w3.entity_by_key("lantern_1").state["lit"]), "restauré : lanterne éteinte")
	check(not w3.entity_by_key("mushroom_brown_1").present, "restauré : champignon mangé absent")
	var apple3 = w3.entity_by_key(apple_key)
	check(apple3 != null and apple3.spawned and apple3.present, "restauré : la pomme tombée est recréée")
	check(int(w3.entity_by_key("apple_tree_1").state["fruits"]) == 3, "restauré : pommes restantes sur l'arbre")
	check(w3.entity_by_key("ball_1").position().distance_to(ball_pos) < 0.05, "restauré : position de la balle")
	check(w3.entity_by_key("inconnu_99") == null, "clé inconnue ignorée")
	# --- Repousse ----------------------------------------------------------------------------------
	var t := float(root.get_node("SimClock").world_time) + 1000.0
	var b3 = w3.entity_by_key("bush_blue_1")
	b3.state = {"berries": 2, "berries_t": t, "berries_p": 0.0}
	w3.update_world(t + 6.0 * 3600.0 + 10.0)
	check(int(b3.state["berries"]) == 4, "update_world : +1 baie toutes les 3 h (%d)" % int(b3.state["berries"]))
	var s0 := {"berries": 1, "berries_t": t, "berries_p": 0.0, "watered_at": t + 3600.0}
	b3.state = s0.duplicate()
	for k in range(1, 13):
		w3.update_world(t + k * 1800.0)
	var many := [int(b3.state["berries"]), snappedf(float(b3.state["berries_p"]), 0.0001)]
	b3.state = s0.duplicate()
	w3.update_world(t + 12 * 1800.0)
	var once := [int(b3.state["berries"]), snappedf(float(b3.state["berries_p"]), 0.0001)]
	check(many == once and many[0] > 1, "repousse indépendante du rythme des appels (%s / %s)" % [str(many), str(once)])
	w3.update_world(t + 3.0 * 86400.0)
	check(not apple3.present and w3.entity_by_key("bush_blue_1").state["berries"] == 8, "pomme au sol pourrie après 2 jours ; buisson plein")
	_drop_world(w3)
