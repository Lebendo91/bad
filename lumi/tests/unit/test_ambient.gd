extends LumiTest
## AmbientLife (faux monde) : grenouilles et papillons vivants, fuite, nuit, sauvegarde ;
## Synth.croak ; Ambience (bus, démarrage).

func run() -> void:
	var StubWorld: GDScript = load("res://tests/lib/stub_world_fx.gd")
	var AL: GDScript = load("res://src/world/ambient_life.gd")
	var AMB: GDScript = load("res://src/audio/ambience.gd")
	var c: PackedFloat32Array = load("res://src/audio/synth.gd").croak(43)
	var peak := 0.0
	var finite := true
	for x in c:
		peak = maxf(peak, absf(x))
		finite = finite and is_finite(x)
	check(c.size() > 2000 and finite, "coassement non vide (%d échantillons)" % c.size())
	check_near(peak, 0.5, 0.01, "coassement normalisé")

	var w = StubWorld.new()
	root.add_child(w)
	w.build(false, true)
	for k in 12:
		w.add_prop("daisy", WorldLayout.MEADOW.x - 3.0 + k * 0.5, WorldLayout.MEADOW.y + (k % 3) * 0.6, k)
	w.add_prop("tree", 22.0, 22.0, 1)
	var amb = AL.new()
	w.add_child(amb)
	amb.setup(w, {"ambient_life": 1.0})
	var frogs := 0
	var flies := 0
	for e in w.entities.values():
		if e.kind == "frog" and e.prop("alive", false) and e.prop("skittish", false) and e.present:
			frogs += 1
		if e.kind == "butterfly" and e.prop("alive", false) and e.prop("flying", false) and e.present:
			flies += 1
	check(frogs == 2 and w.entities.has("frog_0") and w.entities.has("frog_1"), "2 grenouilles vivantes enregistrées")
	check(flies == 5 and w.entities.has("butterfly_4"), "5 papillons vivants enregistrés")
	var shore_ok := true
	for f in amb.frogs:
		var p: Vector3 = f.position()
		var pn := WorldLayout.pond_norm(Vector2(p.x, p.z))
		shore_ok = shore_ok and pn >= 0.93 and pn <= 1.2 and not w.terrain.is_water(p.x, p.z)
	check(shore_ok, "grenouilles sur la rive de l'étang")
	var b0: WorldEntity = amb.butterflies[0]
	var bp := b0.position()
	await frames(90)
	check(b0.position().distance_to(bp) > 0.3, "les papillons volent")

	# Fuite d'une grenouille.
	var frog: WorldEntity = amb.frogs[0]
	var start := frog.position()
	var t0 := Time.get_ticks_msec()
	var f0 := Engine.get_process_frames()
	await amb.flee(frog, start + Vector3(0.3, 0.0, 0.2))
	var nf := Engine.get_process_frames() - f0
	var moved := MathX.flat_dist(frog.position(), start)
	check(moved >= 1.2, "la grenouille a bondi de %.2f m (≥ 1,2)" % moved)
	check(nf >= 40 and nf <= 60, "fuite ≈ 0,8 s (%d images)" % nf)
	check(MathX.flat_dist(frog.position(), start + Vector3(0.3, 0, 0.2)) > MathX.flat_dist(start, start + Vector3(0.3, 0, 0.2)), "elle s'éloigne")
	var bfly: WorldEntity = amb.butterflies[1]
	var by := bfly.position().y
	await amb.flee(bfly, bfly.position() + Vector3(0.2, -0.2, 0.0))
	check(bfly.position().y > by + 0.4, "le papillon s'envole plus haut")

	# Une créature qui arrive vite fait fuir la grenouille.
	var frog2: WorldEntity = amb.frogs[1]
	var fp := frog2.position()
	var lumi := Node3D.new()
	lumi.add_to_group("creature")
	root.add_child(lumi)
	lumi.global_position = fp + Vector3(1.4, 0.0, 0.0)
	for k in 30:
		lumi.global_position = lumi.global_position.move_toward(fp, 2.0 / 60.0)
		await process_frame
	await frames(50)
	check(MathX.flat_dist(frog2.position(), fp) > 1.2, "approche rapide : la grenouille s'enfuit")
	lumi.queue_free()

	# Sauvegarde JSON.
	var saved = JSON.parse_string(JSON.stringify(amb.to_save()))
	var before := frog.position()
	await frames(5)
	amb.from_save(saved)
	check(MathX.flat_dist(frog.position(), before) < 0.05, "from_save restaure la grenouille")

	# Nuit : papillons au repos (absents), lucioles visibles ; retour le jour.
	w.night_value = 1.0
	await frames(75)
	var gone := true
	for e in amb.butterflies:
		gone = gone and not e.present and not e.node.visible
	check(gone, "papillons absents la nuit")
	check(w.entities_near(WorldLayout.MEADOW.x * Vector3.ONE, 60.0).filter(func(e): return e.kind == "butterfly").is_empty(), "entities_near ne les voit plus")
	var ff: MultiMeshInstance3D = amb.get_node("Fireflies")
	check(ff.visible and ff.multimesh.visible_instance_count >= 20, "lucioles visibles la nuit (%d)" % ff.multimesh.visible_instance_count)
	w.night_value = 0.0
	await frames(75)
	var back := true
	for e in amb.butterflies:
		back = back and e.present and e.node.visible
	check(back and not ff.visible, "le jour : papillons revenus, lucioles éteintes")

	# Ambience : bus idempotents, démarrage après la banque de sons.
	AMB.ensure_buses()
	var nb := AudioServer.bus_count
	AMB.ensure_buses()
	check(nb == AudioServer.bus_count and AudioServer.get_bus_index("Ambience") > 0 and AudioServer.get_bus_index("SFX") > 0 and AudioServer.get_bus_index("Voice") > 0, "bus Ambience, SFX, Voice créés une seule fois")
	var ab = AMB.new()
	w.add_child(ab)
	ab.setup(w)
	var t_end := Time.get_ticks_msec() + 20000
	while not ab.started and Time.get_ticks_msec() < t_end:
		await process_frame
	check(ab.started and w.sounds.get_sound("croak") != null, "ambiance démarrée, coassements dans la banque")
	var q: Vector2 = AMB.nearest_stream_point(Vector2(30.0, 0.0))
	check(WorldLayout.stream_distance(q) < 0.01 and q.distance_to(Vector2(30.0, 0.0)) < 13.0, "point du ruisseau le plus proche")
	w.queue_free()
	await frames(2)
