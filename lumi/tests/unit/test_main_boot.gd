extends LumiTest
## Démarrage de l'application complète (scenes/main.tscn) sans fenêtre, sur une base jetable :
## monde construit, créature présente qui bouge, décisions de l'esprit, carnet d'étude masqué
## puis basculé par F1, saisie dans la discussion sans effet sur la caméra, save_all réussi,
## chemin de fermeture qui sauvegarde. ≈ 30 s de jeu à 60 i/s fixes, en moins de 2 min.

var dir := ""


func run() -> void:
	var t_start := Time.get_ticks_msec()
	dir = "user://lumi/test/boot_%d" % OS.get_process_id()
	var saved := []
	root.get_node("Events").saved.connect(func(ok: bool, _ms: float) -> void: saved.append(ok))
	var main = load("res://scenes/main.tscn").instantiate()
	main.db_path = dir + "/lumi.db"
	main.use_llm = false
	main.quit_on_close = false
	root.add_child(main)
	check(main.get_node_or_null("Loading") != null, "écran de chargement affiché pendant le réveil")
	var deadline := Time.get_ticks_msec() + 60000
	while not main.booted_ok and Time.get_ticks_msec() < deadline:
		await process_frame
	if not check(main.booted_ok, "application démarrée"):
		return
	check(main.world.entities.size() > 100, "monde construit (%d objets)" % main.world.entities.size())
	check(main.creature != null and main.creature.is_inside_tree(), "créature présente")
	check(main.camera_rig.camera.current, "caméra active")
	check(main.paper_mat != null and main.store.is_open(), "couche papier et mémoire en place")
	check(main.persistence.first_launch and saved.size() >= 1 and saved[0], "premier lancement : sauvegarde initiale")
	check(not main.insight.visible, "carnet d'étude masqué par défaut")

	# ≈ 30 s de vie autonome.
	var p0: Vector3 = main.creature.global_position
	var far := 0.0
	var path := 0.0
	var prev := p0
	for i in 30:
		await frames(60)
		var p: Vector3 = main.creature.global_position
		path += p.distance_to(prev)
		prev = p
		far = maxf(far, p.distance_to(p0))
	check(main.get_node_or_null("Loading") == null, "écran de chargement retiré")
	check(path > 0.5 and far > 0.3, "Lumi bouge tout seul (%.1f m parcourus, %.1f m du départ)" % [path, far])
	if main.mind != null:
		var st: Dictionary = main.mind.stats() if main.mind.has_method("stats") else {}
		check(int(st.get("decisions", 0)) >= 3, "l'esprit décide (%d décisions en 30 s)" % int(st.get("decisions", 0)))

	# F1 : carnet d'étude.
	_key(KEY_F1)
	await frames(2)
	check(main.insight.visible and not (main.insight.data.get("emotions", []) as Array).is_empty(), "F1 : carnet visible et rempli")
	_key(KEY_F1)
	await frames(2)
	check(not main.insight.visible, "F1 : carnet masqué")

	# La saisie dans la discussion ne pilote pas la caméra. Témoin : sans focus, la touche y arrive.
	_key(KEY_PAGEUP, true)
	await frames(2)
	check(bool(main.camera_rig._keys.get(KEY_PAGEUP, false)), "témoin : sans saisie, Page préc. atteint la caméra")
	_key(KEY_PAGEUP, false)
	await frames(2)
	main.chat.focus_input()
	await frames(2)
	var yaw: float = main.camera_rig.yaw
	for k in [KEY_UP, KEY_PAGEUP, KEY_LEFT]:
		_key(k, true)
	_key(KEY_A, true, "a".unicode_at(0))
	await frames(20)
	var reached := []
	for k in [KEY_UP, KEY_PAGEUP, KEY_LEFT]:
		if bool(main.camera_rig._keys.get(k, false)):
			reached.append(OS.get_keycode_string(k))
	# (le lacet peut bouger seul : recentrage lent derrière Lumi ; on vérifie les touches elles-mêmes)
	check(reached.is_empty(), "touches tapées dans la discussion : aucune n'atteint la caméra %s (lacet %.3f → %.3f)" % [str(reached), yaw, main.camera_rig.yaw])
	check(main.chat.input_text() == "a", "le texte tapé va dans la discussion")
	for k in [KEY_UP, KEY_PAGEUP, KEY_LEFT, KEY_A]:
		_key(k, false)
	main.chat.set_input_text("")
	main.chat.get_viewport().gui_release_focus()

	var n := saved.size()
	check(main.persistence.save_all("test") and saved.size() == n + 1 and saved[-1], "save_all réussi (%.1f ms)" % main.persistence.last_save_ms)
	var count: int = main.persistence.save_count
	main.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(main.persistence.save_count == count + 1 and main.persistence.last_reason == "fermeture" and not main.store.is_open(),
		"fermeture : sauvegarde puis base fermée")
	main.queue_free()
	await frames(2)
	var ms := Time.get_ticks_msec() - t_start
	check(ms < 120000, "durée du test < 2 min (%d s)" % (ms / 1000))
	_cleanup(ProjectSettings.globalize_path(dir))


func _key(code: Key, pressed := true, unicode := 0) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	ev.unicode = unicode
	root.push_input(ev)


func _cleanup(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_cleanup(path.path_join(sub))
	DirAccess.remove_absolute(path)
