extends LumiTest
## Interaction à double sens : Lumi pose d'elle-même une question sur une chose qu'elle ne sait
## pas nommer, puis une réponse courte (« une pomme ») la lui apprend ; elle parle dès le départ.


func run() -> void:
	check(Language.new().level() >= 3, "elle parle en phrases dès le premier jour")
	var dir := "user://lumi/test/wonder_%d" % OS.get_process_id()
	var store := MemoryStore.new()
	check(store.open(dir + "/lumi.db"), "base temporaire ouverte")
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
	mind._born_t = -100.0   # le délai avant la question du prénom est écoulé
	var asked := []
	mind.wonder.connect(func(i: Dictionary) -> void: asked.append(i))
	for k in 120:
		await physics_frames(30)
		if asked.size() >= 2:
			break
	check(asked.size() >= 1, "Lumi pose spontanément une question (%d)" % asked.size())
	var kinds := asked.map(func(i: Dictionary) -> String: return str(i["kind"]))
	check("owner_name" in kinds, "elle demande ton prénom")
	var obj: Variant = null
	for i in asked:
		if i["kind"] == "object":
			obj = i
	if obj == null:
		for k in 200:
			mind._last_wonder_t = -1000.0
			mind._asked = {}
			await physics_frames(30)
			for i in asked:
				if i["kind"] == "object":
					obj = i
			if obj != null:
				break
	check(obj != null and str(obj["label"]).contains("chose"), "elle décrit sans nommer ce qu'elle ne connaît pas (%s)" % [obj])
	if obj != null:
		check(mind.open_question() == "object", "la question reste ouverte")
		var r: Dictionary = mind.on_owner_message("une pomme", {"intent": "teach_name", "intents": ["teach_name"], "slots": {"name": "pomme", "article": "une"}, "name": "pomme", "sentiment": 0.0, "confidence": 0.9})
		check(r.has("taught") and bool(r["taught"]["ok"]), "ta réponse lui apprend le nom (%s)" % [r.get("taught")])
	store.close()
