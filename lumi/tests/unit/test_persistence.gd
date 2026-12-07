extends LumiTest
## Persistance : temps écoulé (borné, horloge reculée), premier lancement (base vide ou absente),
## aller-retour sauvegarde/chargement (objets du monde, créature, horloge, esprit), vie hors
## ligne écrite en mémoire (épisodes simulés), copie de secours quotidienne, Events.saved.
## M7 en deux processus : un premier processus démarre l'application sans fenêtre sur une base
## temporaire, apprend « je m'appelle Camille » par le dialogue, sauvegarde et quitte ; un second
## recharge la même base et vérifie que le prénom est réutilisé. Le lancement des processus
## (OS.execute) n'existe que dans cet outillage de test. Classes à autoloads chargées par load().

const HOUR := 3600.0

var dir := ""
var saved_events: Array = []


func run() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("--m7="):
			await _m7_child(a.trim_prefix("--m7="))
			return
	dir = "user://lumi/test/persistence_%d" % OS.get_process_id()
	root.get_node("Events").saved.connect(func(ok: bool, ms: float) -> void: saved_events.append([ok, ms]))
	_test_elapsed()
	_test_first_launch()
	await _test_round_trip()
	_test_m7()
	_cleanup(ProjectSettings.globalize_path(dir))


func _test_elapsed() -> void:
	var e := Persistence.elapsed_since(1000.0, 1000.0 + 8.0 * HOUR, 168.0, 1.0)
	check(e["sim"] == 8.0 * HOUR and e["advance"] == 8.0 * HOUR and not e["backwards"], "absence de 8 h : 8 h simulées")
	e = Persistence.elapsed_since(5000.0, 4000.0, 168.0, 1.0)
	check(e["sim"] == 0.0 and e["advance"] == 0.0 and e["backwards"] and e["behind"] == 1000.0, "horloge système reculée → 0")
	e = Persistence.elapsed_since(0.0, 200.0 * HOUR, 168.0, 1.0)
	check(e["sim"] == 168.0 * HOUR and e["capped"] and e["advance"] == 200.0 * HOUR, "plafond : 168 h simulées, horloge à l'heure réelle")
	e = Persistence.elapsed_since(0.0, 2.0 * HOUR, 168.0, 3.0)
	check(e["sim"] == 6.0 * HOUR, "× time_scale")
	check(Persistence.seed_for(3, 123.5) == Persistence.seed_for(3, 123.5) and Persistence.seed_for(3, 123.5) != Persistence.seed_for(4, 123.5),
		"graine tirée de la sauvegarde (stable)")


func _new_world():
	var w = load("res://src/world/world.gd").new()
	root.add_child(w)
	w.build({"sounds": false, "ambient_life": 0.3})
	return w


func _drop(n: Node) -> void:
	if n != null and is_instance_valid(n):
		n.get_parent().remove_child(n)
		n.free()


func _states(w) -> String:
	var d := {}
	for k in w.entities:
		var e = w.entities[k]
		if not bool(e.prop("alive", false)):
			d[k] = [e.present, e.state]
	return JSON.stringify(d)


func _test_first_launch() -> void:
	var p := Persistence.new(null)
	var info: Dictionary = p.restore(null)
	check(info["first_launch"] and p.creature_pose.is_empty(), "base absente : premier lancement, rien à restaurer")
	check(not p.save_all("test"), "base absente : sauvegarde refusée proprement")
	p.free()
	var store := MemoryStore.new()
	check(store.open(dir + "/vide.db"), "base vide ouverte")
	p = Persistence.new(store)
	info = p.restore(null)
	check(info["first_launch"] and p.mind_state.is_empty() and p.offline.is_empty(), "base vide : premier lancement")
	p.free()
	store.close()


func _test_round_trip() -> void:
	var clock := root.get_node("SimClock")
	var store := MemoryStore.new()
	check(store.open(dir + "/lumi.db"), "base ouverte")
	var w1 = _new_world()
	var c1 = load("res://src/creature/creature.gd").new()
	w1.add_child(c1)
	c1.setup(w1)
	var m1 = _new_mind(w1, c1, store)
	var has_mind: bool = m1 != null
	var p1 := Persistence.new(store)
	root.add_child(p1)
	p1.restore(w1)
	p1.setup(w1, c1, m1)
	# Modifications : objets du monde, créature, horloge, esprit.
	var bush = null
	var lantern = null
	for k in w1.entities:
		var e = w1.entities[k]
		if bush == null and e.state.has("berries"):
			bush = e
		if lantern == null and bool(e.prop("light_toggle", false)):
			lantern = e
	bush.state["berries"] = 3
	if lantern != null:
		w1.set_lantern_lit(lantern, false)
		lantern.state["lit"] = false
	var target := Vector3(4.0, w1.height_at(4.0, 6.5) + 0.02, 6.5)
	c1.teleport(target, 1.2)
	await physics_frames(2)
	target = c1.global_position
	var t_save: float = floor(float(clock.world_time) / 60.0) * 60.0 + 7.5
	clock.set_world_time(t_save)
	if m1 != null:
		m1.on_owner_message("Je m'appelle Camille", {"intent": "owner_name", "name": "Camille", "slots": {"name": "Camille"}, "sentiment": 0.2})
	var n_ev := saved_events.size()
	check(p1.save_all("test"), "save_all réussi")
	check(saved_events.size() == n_ev + 1 and saved_events[-1][0], "Events.saved(ok, ms) émis (%.1f ms)" % (saved_events[-1][1] if saved_events.size() > n_ev else -1.0))
	check(p1.last_save_ms < 500.0, "sauvegarde rapide (%.1f ms)" % p1.last_save_ms)
	var backups: Array = store.db.list_backups()
	check(backups.size() >= 1 and str(backups[0]["tag"]) == "quotidienne", "copie de secours quotidienne")
	var n_backups := backups.size()
	p1.save_all("test")
	check(store.db.list_backups().size() == n_backups, "une seule copie quotidienne par jour")
	var n_inst := -1
	if has_mind:
		# Sauvegarde automatique légère : l'esprit sans ses croyances, rangées dans leur propre instantané.
		check(p1.save_all("auto"), "sauvegarde automatique légère réussie")
		var ms_light := store.load_snapshot("mind")
		var bel := store.load_snapshot("mind_beliefs")
		check(not ms_light.is_empty() and not ms_light.has("beliefs") and not bel.is_empty(), "croyances rangées à part (esprit léger : %d o)" % JSON.stringify(ms_light).length())
		n_inst = m1.beliefs.instances.size()
	var snap_states := _states(w1)
	var last_unix := float(store.meta_get(Persistence.META_LAST_UNIX, 0.0))
	var count := int(store.meta_get(Persistence.META_SAVE_COUNT, 0))
	check(count == (3 if has_mind else 2) and last_unix > 0.0, "méta : compteur de sauvegardes (%d) et dernier temps réel" % count)
	_drop(m1)
	_drop(p1)
	_drop(w1)
	store.close()

	# « Redémarrage » sans absence : tout revient à l'identique.
	clock.set_world_time(t_save + 999.0)
	store = MemoryStore.new()
	store.open(dir + "/lumi.db")
	var w2 = _new_world()
	var p2 := Persistence.new(store)
	root.add_child(p2)
	var info: Dictionary = p2.restore(w2, last_unix)
	check(not info["first_launch"] and float(info["simulated"]) == 0.0, "rechargement : pas d'absence")
	if not check(_states(w2) == snap_states, "états des objets du monde identiques"):
		var a: Dictionary = JSON.parse_string(snap_states)
		var b: Dictionary = JSON.parse_string(_states(w2))
		for k in a:
			if JSON.stringify(a[k]) != JSON.stringify(b.get(k)):
				printerr("  %s : %s ≠ %s" % [k, JSON.stringify(a[k]), JSON.stringify(b.get(k))])
				break
	check(int(w2.entity_by_key(bush.key).state["berries"]) == 3, "baies du buisson restaurées (3)")
	check(absf(float(clock.world_time) - t_save) < 1e-6, "horloge restaurée (%.3f ≈ %.3f)" % [float(clock.world_time), t_save])
	var c2 = load("res://src/creature/creature.gd").new()
	w2.add_child(c2)
	c2.setup(w2)
	p2.apply_creature_pose(c2)
	check(Vector2(c2.global_position.x, c2.global_position.z).distance_to(Vector2(target.x, target.z)) < 1e-3
		and absf(c2.global_position.y - target.y) < 0.1, "créature à sa position sauvegardée")
	check(absf(angle_difference(c2.rotation.y, 1.2)) < 1e-3, "orientation de la créature restaurée")
	var m2 = _new_mind(w2, c2, store)
	if m2 != null:
		check(str(m2.get_snapshot().get("owner_name", "")) == "Camille", "état de l'esprit restauré (prénom appris)")
		check(m2.beliefs.instances.size() == n_inst, "croyances rechargées depuis leur instantané (%d objets)" % n_inst)
	_drop(m2)
	_drop(c2)
	_drop(p2)
	_drop(w2)
	store.close()

	# Redémarrage après 8 h d'absence : vie hors ligne écrite en mémoire, marquée simulée.
	store = MemoryStore.new()
	store.open(dir + "/lumi.db")
	var w3 = _new_world()
	var p3 := Persistence.new(store)
	root.add_child(p3)
	info = p3.restore(w3, last_unix + 8.0 * HOUR)
	check(float(info["simulated"]) == 8.0 * HOUR, "absence de 8 h simulée")
	check(absf(float(clock.world_time) - (t_save + 8.0 * HOUR)) < 1e-6, "horloge +8 h")
	var abs_ep := {}
	for ep in store.recent_episodes(50):
		if str(ep["kind"]) == "absence":
			abs_ep = ep
			break
	check(not abs_ep.is_empty() and bool(abs_ep["simulated"]) and str(abs_ep["summary"]) == str(info["summary"]), "épisode d'absence en mémoire, marqué simulé")
	var day := int(floor((t_save + 8.0 * HOUR) / 86400.0))
	var sim_lines := 0
	for d in [day - 1, day]:
		for r in store.journal_for_day(d):
			if bool(r["simulated"]):
				sim_lines += 1
	check(sim_lines >= 1, "journal : %d ligne(s) simulée(s)" % sim_lines)
	if has_mind:
		var ms: Dictionary = p3.mind_state
		check(ms.get("needs") is Dictionary and JSON.stringify(ms["effects"]) == JSON.stringify(store.load_snapshot("mind")["effects"]),
			"esprit après absence : besoins mis à jour, modèle d'effets inchangé")
	_drop(p3)
	_drop(w3)
	store.close()


func _new_mind(w, c, store):
	if not ResourceLoader.exists("res://src/mind/mind.gd"):
		return null
	var scr = load("res://src/mind/mind.gd")
	if scr == null or not scr.can_instantiate():
		return null
	var m = scr.new()
	root.add_child(m)
	m.setup(w, c, store)
	return m


# --- M7 : deux processus -------------------------------------------------------------------------

func _test_m7() -> void:
	var db := dir + "/m7/lumi.db"
	var base := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--audio-driver", "Dummy",
		"--fixed-fps", "60", "-s", "res://tests/unit/test_persistence.gd", "--", "--db=" + db, "--no-llm"]
	var t0 := Time.get_ticks_msec()
	var out1 := []
	var code1 := OS.execute(OS.get_executable_path(), base + ["--m7=learn"], out1, true)
	var txt1 := "".join(out1)
	check(code1 == 0 and txt1.contains("M7 appris"), "M7 processus 1 : le prénom est appris, sauvegardé, puis l'application quitte (code %d)" % code1)
	if code1 != 0:
		printerr(txt1.right(1500))
	var out2 := []
	var code2 := OS.execute(OS.get_executable_path(), base + ["--m7=check"], out2, true)
	var txt2 := "".join(out2)
	check(code2 == 0 and txt2.contains("M7 retrouvé"), "M7 processus 2 : le prénom est réutilisé après relance (code %d)" % code2)
	if code2 != 0:
		printerr(txt2.right(1500))
	print("  (M7 : %d ms pour les deux processus)" % (Time.get_ticks_msec() - t0))


## Processus enfant : démarre la pile complète (scenes/main.tscn) sur la base passée par --db.
func _m7_child(mode: String) -> void:
	var deadline := Time.get_ticks_msec() + 90000
	var main = load("res://scenes/main.tscn").instantiate()
	main.quit_on_close = false
	root.add_child(main)
	while not main.booted_ok and Time.get_ticks_msec() < deadline:
		await process_frame
	if not check(main.booted_ok and main.mind != null, "pile démarrée avec l'esprit"):
		return
	if mode == "learn":
		var said := []
		root.get_node("Events").lumi_said.connect(func(t: String) -> void: said.append(t))
		main.dialogue.send("Je m'appelle Camille")
		while said.is_empty() and Time.get_ticks_msec() < deadline:
			await process_frame
		check(not said.is_empty(), "Lumi répond (« %s »)" % (said[0] if not said.is_empty() else ""))
		check(str(main.mind.get_snapshot().get("owner_name", "")) == "Camille", "l'esprit retient le prénom")
		check(main.request_quit() and not main.store.is_open(), "fermeture : sauvegarde complète puis base fermée")
		if failures == 0:
			print("M7 appris")
	else:
		var snap: Dictionary = main.mind.get_snapshot()
		check(str(snap.get("owner_name", "")) == "Camille", "instantané de l'esprit : prénom retrouvé")
		check(str(main.dialogue.call("_owner", snap)) == "Camille", "le dialogue réutilise le prénom")
		var hist := false
		for m in main.dialogue.get_history(30):
			hist = hist or str(m.get("text", "")).contains("Camille")
		check(hist, "l'échange précédent est dans l'historique rechargé")
		main.request_quit()
		if failures == 0:
			print("M7 retrouvé")


func _cleanup(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_cleanup(path.path_join(sub))
	DirAccess.remove_absolute(path)
