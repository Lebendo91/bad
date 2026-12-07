extends LumiTest
## Perception (faux monde : vrai Terrain + entités de l'EntityFactory + mur) : champ de vision,
## toucher, occultation, nuit et lueur, indépendance vis-à-vis de la vérité du monde,
## événements, sol → carte, coût appris sous les pieds, coût d'un tick.

const L := Vector2(0.0, -14.0)        ## prairie, presque plate
const PERCEPT_KEYS := ["key", "pos", "features", "dist", "bearing", "conf", "seen", "touched", "fresh", "pos_sd", "feat_sd"]

## Chargés à l'exécution : Terrain dépend de l'autoload Log, inconnu à la compilation d'un script -s.
var w
var body


func _ticks(p: Perception, n: int) -> Dictionary:
	var seen := {}
	var felt := {}
	var keys_ok := true
	for i in n:
		p.tick(0.2)
		for pc in p.percepts:
			keys_ok = keys_ok and pc.keys() == PERCEPT_KEYS and (pc["features"] as PackedFloat32Array).size() == 14
			if pc["seen"]:
				seen[pc["key"]] = true
			elif pc["touched"]:
				felt[pc["key"]] = true
	return {"seen": seen, "felt": felt, "keys_ok": keys_ok}


func _events(b: Beliefs, after: int, type: String, key := "") -> Array:
	var out := []
	for e in b.events_after(after):
		if e["type"] == type and (key == "" or e["key"] == key):
			out.append(e)
	return out


func _new_mind() -> Array:
	var b := Beliefs.new()
	var p := Perception.new()
	p.setup(w, body, b)
	return [p, b]


func run() -> void:
	var t0 := Time.get_ticks_msec()
	var stub: GDScript = load("res://tests/lib/stub_world_mind.gd")
	w = stub.new()
	root.add_child(w)
	w.build_world()
	body = stub.FakeBody.new()
	body.world = w
	w.add_child(body)
	body.place(L.x, L.y, Vector3(0, 0, -1))          # regarde vers le nord (−Z)
	w.add_entity("ball", "ball_front", 0.5, -18.0)     # 4 m devant
	w.add_entity("pebble", "pebble_back", 0.0, -10.0)  # 4 m derrière
	w.add_entity("apple", "apple_touch", 0.3, -13.55)  # 0,5 m derrière : senti
	w.add_entity("boulder", "rock", 3.0, -19.0, 2)     # rocher devant à droite
	w.add_entity("daisy", "daisy_hidden", 3.75, -20.26)   # caché derrière le rocher
	w.add_entity("daisy", "daisy_open", -3.75, -20.26)    # symétrique, à découvert
	w.add_entity("ball", "ball_far", 0.0, -23.5)       # 9,5 m : visible le jour seulement
	w.add_entity("mushroom_glow", "glow", -2.0, -24.0) # 10 m, luit
	w.add_entity("mushroom_brown", "brown", 2.0, -24.0)
	w.add_wall(-6.0, -17.0, Vector3(2.5, 2.0, 0.4))
	w.add_entity("ball", "ball_walled", -8.05, -18.02) # derrière le mur
	await physics_frames(3)
	print("  monde de test prêt en %d ms" % (Time.get_ticks_msec() - t0))

	# 1) Vision de jour.
	var m := _new_mind()
	var p: Perception = m[0]
	var b: Beliefs = m[1]
	var r := _ticks(p, 6)
	var seen: Dictionary = r["seen"]
	check(r["keys_ok"], "percepts : seulement {clé, position, apparence(14), distance, cap, confiance…}")
	check(seen.has("ball_front") and seen.has("daisy_open") and seen.has("ball_far"), "objets devant visibles")
	check(not seen.has("pebble_back") and not r["felt"].has("pebble_back"), "objet derrière, hors champ : invisible")
	check(r["felt"].has("apple_touch") and not seen.has("apple_touch"), "objet derrière à 0,5 m : senti par le toucher")
	check(seen.has("rock") and not seen.has("daisy_hidden"), "fleur cachée derrière le rocher : invisible")
	check(not seen.has("ball_walled"), "balle derrière le mur : invisible")
	check(int(p.stats["max_obj_rays"]) <= Perception.MAX_RAYS, "≤ 24 rayons d'occultation par tick (max %d)" % p.stats["max_obj_rays"])
	check(_events(b, 0, "new_thing", "ball_front").size() == 1, "événement new_thing (une seule fois)")
	check(int(b.instance("ball_front")["concept_id"]) > 0, "concept reconnu à l'observation nette")
	var bf: Dictionary = b.instance("ball_front")
	check((bf["pos"] as Vector3).distance_to(w.entities["ball_front"].position()) < 0.3, "position crue proche (bruit ∝ distance)")
	# 2) Nuit : portée 6 m, 12 m pour ce qui luit.
	w.night_value = 1.0
	r = _ticks(p, 6)
	seen = r["seen"]
	check(seen.has("ball_front") and not seen.has("ball_far") and not seen.has("brown"), "nuit : portée réduite (rien au-delà de 6 m)")
	check(seen.has("glow"), "nuit : le champignon lumineux reste visible à 10 m")
	w.night_value = 0.0
	_ticks(p, 3)

	# 3) Événements : moved, missing, sound, splash, corps.
	var id0 := b.last_event_id()
	w.move_entity("ball_front", 2.5, -18.0)
	_ticks(p, 3)
	check(_events(b, id0, "moved", "ball_front").size() == 1, "moved : balle déplacée de 2 m")
	w.entities["daisy_open"].present = false
	_ticks(p, 6)
	check(_events(b, id0, "missing", "daisy_open").size() == 1 and b.instance("daisy_open")["gone"], "missing : la fleur attendue n'est plus là")
	w.entities["daisy_open"].present = true
	_ticks(p, 4)
	check(not b.instance("daisy_open")["gone"], "objet revu : plus considéré comme disparu")
	var h: float = w.height_at(5.0, -14.0)
	var events_node := root.get_node("Events")
	events_node.world_sound.emit(Vector3(5.0, h, -14.0), 0.5, "clac")
	events_node.world_sound.emit(Vector3(0.0, h, -34.0), 0.3, "lointain")
	events_node.splash.emit(Vector3(-1.0, h, -19.0), 0.6)
	_ticks(p, 1)
	var snd := _events(b, id0, "sound")
	check(snd.size() == 1 and (snd[0]["data"]["dir"] as Vector3).x > 0.8 and snd[0]["data"]["timbre"] == "clac", "son à 5 m à l'est entendu avec sa direction ; son trop lointain ignoré")
	check(_events(b, id0, "splash").size() == 1, "éclaboussure entendue")
	body.bumped.emit("ball_front", 0.7)
	body.blocked.emit(body.global_position, "mur")
	body.fell_in_water.emit()
	body.jump_finished.emit({"start": body.global_position, "end": body.global_position, "landed_on": "rock", "height_gain": 0.4, "fell": false})
	_ticks(p, 1)
	check(_events(b, id0, "bumped", "ball_front").size() == 1 and _events(b, id0, "fell_in_water").size() == 1 \
			and _events(b, id0, "jump_finished", "rock").size() == 1, "événements du corps (bumped, fell_in_water, jump_finished)")
	check(_events(b, id0, "blocked").size() == 1 and b.map.is_solid(body.global_position + Vector3(0, 0, -0.6)), "blocked : cellule devant marquée solide")

	# 4) Sol vu → carte ; obstacle découvert en regardant le mur ; contournement.
	var ahead := Vector3(L.x, 0, L.y - 5.0)
	check(b.map.known_fraction() > 0.0 and b.map.is_known(ahead) and not b.map.is_known(Vector3(L.x, 0, L.y + 9.0)), "sol devant connu, sol derrière inconnu (%.2f %% de la carte)" % (100.0 * b.map.known_fraction()))
	check(b.map.visits_at(body.global_position) >= 1, "visite de la cellule sous les pieds")
	body.place(L.x, L.y, Vector3(-6.0, 0, -3.0))
	_ticks(p, 25)
	var wall_solid: bool = b.map.is_solid(Vector3(-6.0, 0, -17.0)) or b.map.is_solid(Vector3(-5.5, 0, -17.0)) or b.map.is_solid(Vector3(-6.5, 0, -17.0))
	check(wall_solid, "mur découvert par les rayons de sol")
	var path: PackedVector3Array = b.map.plan(body.global_position, Vector3(-7.0, 0, -19.5))
	var crosses := false
	for k in range(1, path.size()):
		for s in 11:
			crosses = crosses or b.map.is_solid(path[k - 1].lerp(path[k], s / 10.0))
	check(not path.is_empty() and not crosses, "le chemin vers l'arrière du mur évite les cellules solides")

	# 5) Indépendance vis-à-vis de la vérité du monde : sorte, propriétés, état absurdes
	#    => percepts strictement identiques (même graine, même scène).
	body.place(L.x, L.y, Vector3(0, 0, -1))
	var runs := []
	for variant in 2:
		if variant == 1:
			for e in w.entities.values():
				e.kind = "§absurde§"
				e.props = {"rigid": -99.0, "edible": 1e9, "glow_touch": "oui"}
				e.state = {"lit": "peut-être", "water": -1}
		var mm := _new_mind()
		var trace := []
		for i in 8:
			mm[0].tick(0.2)
			trace.append(var_to_str(mm[0].percepts))
		mm[0].teardown()
		runs.append(trace)
	check(runs[0] == runs[1] and runs[0][7].length() > 200, "sorte/propriétés/état absurdes : percepts identiques")
	var src_ok := true
	var rx := RegEx.create_from_string("\\.(kind|props|state)\\b|\\.prop\\(|WorldLayout")
	for f in ["perception.gd", "beliefs.gd", "cognitive_map.gd"]:
		for line in FileAccess.get_file_as_string("res://src/mind/" + f).split("\n"):
			var code := line.split("#")[0]
			if rx.search(code) != null:
				src_ok = false
				printerr("  accès interdit dans %s : %s" % [f, line.strip_edges()])
	check(src_ok, "le code de l'esprit ne lit ni sorte, ni propriétés, ni état, ni WorldLayout")

	# 6) Sous les pieds : vitesse obtenue → coût appris de la classe de sol.
	var mw := _new_mind()
	body.pose = "walk"
	body.ground_override = 0
	var z := L.y
	for i in 12:
		z -= 0.2
		body.place(L.x, z, Vector3(0, 0, -1))
		mw[0].tick(0.2)
	body.ground_override = 4
	for i in 15:
		z -= 0.08
		body.place(L.x, z, Vector3(0, 0, -1))
		mw[0].tick(0.2)
	var cm: CognitiveMap = mw[1].map
	check(cm.learned_speed(0) > 0.9 and cm.learned_speed(4) < 0.65, "coût appris sous les pieds : classe 0 %.2f, classe 4 %.2f" % [cm.learned_speed(0), cm.learned_speed(4)])
	body.pose = "stand"
	body.ground_override = -1
	mw[0].teardown()

	# 7) Coût d'un tick avec ~60 entités proches (tête qui tourne).
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var kinds := ["tree", "pine", "birch", "boulder", "stump", "bush", "daisy", "poppy", "tulip", "mushroom_red", "ball", "pebble", "apple", "pinecone", "log", "flat_rock"]
	for i in 50:
		var a := rng.randf() * TAU
		var d := 1.5 + rng.randf() * 13.0
		w.add_entity(kinds[i % kinds.size()], "x%d" % i, L.x + cos(a) * d, L.y + sin(a) * d, i)
	await physics_frames(3)
	var mp := _new_mind()
	var pp: Perception = mp[0]
	for i in 10:
		pp.tick(0.2)
	pp.reset_stats()
	for i in 150:
		body.place(L.x, L.y, Vector3(sin(i * 0.3), 0, -cos(i * 0.3)))
		pp.tick(0.2)
	var ms := pp.mean_tick_ms()
	print("  tick de perception : %.3f ms en moyenne (max %.3f ms), %d candidats, %d percepts, %d rayons d'objets + %d de sol" % [
		ms, float(pp.stats["max_us"]) / 1000.0, pp.stats["candidates"], pp.stats["percepts"], pp.stats["obj_rays"], pp.stats["ground_rays"]])
	check(int(pp.stats["candidates"]) >= 55, "≈ 60 entités candidates (%d)" % pp.stats["candidates"])
	check(ms <= 1.5, "tick moyen ≤ 1,5 ms (%.3f ms)" % ms)
	check(int(pp.stats["max_obj_rays"]) <= Perception.MAX_RAYS, "≤ 24 rayons d'occultation par tick avec 60 entités")

	# 8) Intégration : vrai World + vraie Creature qui marche du nid vers la prairie.
	w.queue_free()
	await physics_frames(2)
	var world = load("res://src/world/world.gd").new()
	root.add_child(world)
	world.build({})
	var lumi = load("res://src/creature/creature.gd").new()
	world.add_child(lumi)
	lumi.setup(world)
	lumi.global_position = world.spawn_point()
	await physics_frames(10)
	var bi := Beliefs.new()
	var pi := Perception.new()
	pi.setup(world, lumi, bi)
	lumi.go_to(Vector3(0.5, 0.0, -6.0))
	var seen_real := {}
	for f in 480:
		await physics_frame
		if f % 12 == 0:
			pi.tick(0.2)
			for pc in pi.percepts:
				if pc["seen"]:
					seen_real[pc["key"]] = true
	var n_new := _events(bi, 0, "new_thing").size()
	var walked := 0
	for c in CognitiveMap.MAX_CLASSES:
		walked += bi.map.speed_n[c]
	print("  monde réel : %d objets vus, %d new_thing, carte %.2f %%, %d traversées, tick %.3f ms (max %.3f)" % [
		seen_real.size(), n_new, 100.0 * bi.map.known_fraction(), walked, pi.mean_tick_ms(), float(pi.stats["max_us"]) / 1000.0])
	check(seen_real.size() >= 3 and n_new >= 3, "monde réel : objets vus et nouveautés signalées")
	check(bi.map.known_fraction() > 0.003 and walked > 0, "monde réel : sol cartographié et vitesse apprise en marchant")
	check(not bi.map.plan(lumi.global_position, Vector3(0.0, 0.0, -14.0)).is_empty(), "monde réel : plan vers la prairie")
	check(pi.mean_tick_ms() <= 1.5, "monde réel : tick moyen ≤ 1,5 ms (%.3f ms)" % pi.mean_tick_ms())
	pi.teardown()
