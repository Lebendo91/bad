extends LumiTest
## Non-régression : après une approche réussie, le geste est à portée (plus de « trop loin »).
## Vrai monde, vrai corps, esprit réel ; options imposées (non interruptibles) sur des objets
## dressés et minces, dont la taille apparente est surtout la hauteur (arbres, bouleau, pin,
## tournesol), et sur des objets larges et bas. Avant le correctif, le rayon estimé (0,3 × taille)
## arrêtait Lumi hors de portée des troncs et la reprise « se rapprocher » ne bougeait pas.

const KINDS := ["tree", "big_tree", "birch", "pine", "apple_tree", "sunflower", "bench", "flat_rock", "boulder", "log"]


func run() -> void:
	var dir := "user://lumi/test/approach_%d" % OS.get_process_id()
	var store := MemoryStore.new()
	check(store.open(dir + "/lumi.db"), "base temporaire ouverte")
	var clock: Node = root.get_node("SimClock")
	clock.call("set_world_time", floor(float(clock.get("world_time")) / 86400.0) * 86400.0 + 10.0 * 3600.0)
	var world = load("res://src/world/world.gd").new()
	root.add_child(world)
	world.build({})
	var creature = load("res://src/creature/creature.gd").new()
	world.add_child(creature)
	creature.setup(world)
	creature.teleport(world.spawn_point())
	var mind = load("res://src/mind/mind.gd").new()
	root.add_child(mind)
	mind.setup(world, creature, store)
	await physics_frames(10)
	var acts := 0
	var too_far := 0
	var done := 0
	var tried := 0
	for kind in KINDS:
		for verb in ["touch", "look"]:
			var target = _target(world, kind)
			if target == null:
				continue
			var e = target[0]
			var start: Vector3 = target[1]
			var to: Vector3 = e.position() - start
			creature.teleport(Vector3(start.x, world.height_at(start.x, start.z) + 0.03, start.z), atan2(-to.x, -to.z))
			await physics_frames(40)   # l'esprit perçoit l'objet
			if mind.beliefs.instance(e.key).is_empty():
				continue
			var o: Option = Option.interact(e.key, verb, e.kind) if verb == "touch" else Option.investigate(e.key, e.kind)
			o.interruptible = false
			if mind.current != null and mind.current.is_running():
				mind.current.abort(mind, "test")
				mind._end_option(mind.current)
			mind._start_option(o)
			tried += 1
			var t := 0.0
			while o.is_running() and t < 45.0:
				await process_frame
				t += 1.0 / 60.0
			if o.is_running():
				o.abort(mind, "test")
			var fails := PackedStringArray()
			for r in o.results:
				acts += 1
				var f := str((r as Dictionary).get("fail", ""))
				fails.append(f if f != "" else "ok")
				if f == "trop loin":
					too_far += 1
			if o.status == Option.DONE:
				done += 1
			print("  %-10s %-5s r = %.2f, rayon estimé %.2f : %s, gestes %s" % [kind, verb, e.radius, mind.target_radius(e.key),
				"réussi" if o.status == Option.DONE else "échec (%s)" % o.fail_reason, fails])
	print("  %d options, %d réussies, %d gestes, %d « trop loin » ; stats esprit : trop loin %d" % [tried, done, acts, too_far, mind.stats()["too_far"]])
	check(tried >= 14, "au moins 14 approches essayées (%d)" % tried)
	check(too_far == 0, "aucun « trop loin » après l'approche (%d sur %d gestes)" % [too_far, acts])
	check(done >= tried - 2, "les options aboutissent (%d sur %d)" % [done, tried])
	mind.teardown()
	mind.queue_free()
	store.close()


## Objet de cette sorte, le plus proche du nid, avec un point de départ sec et dégagé à ~3 m.
func _target(world, kind: String):
	var base: Vector3 = world.spawn_point()
	var best = null
	var best_d := INF
	for e in world.entities.values():
		if e.kind != kind or not e.present or e.spawned:
			continue
		var c: Vector3 = e.position()
		var d := MathX.flat_dist(c, base)
		if d >= best_d:
			continue
		for k in 8:
			var p: Vector3 = c + Vector3(cos(TAU * k / 8.0), 0, sin(TAU * k / 8.0)) * (e.radius + 2.6)
			if world.water_depth_at(p.x, p.z) <= 0.0 and not world.near_water(p, 1.5) and world.entities_near(p, 0.8).is_empty() \
					and absf(world.height_at(p.x, p.z) - world.height_at(c.x, c.z)) < 0.6:
				best = [e, p]
				best_d = d
				break
	return best
