extends LumiTest
## Vie autonome : vrai monde, vrai corps, esprit complet sur une base temporaire, SIM_SECONDS
## de temps simulé (--fixed-fps 60), sans aucune entrée. Critères M2 (≥ 1 décision / 5 s,
## ≥ 5 types d'options), déplacements, interactions, baisse de l'erreur de prédiction des effets,
## aucune erreur de script, coût de l'esprit par image ; puis sauvegarde et relecture de l'état.

const SIM_SECONDS := 600.0
const WINDOW := 5.0


class ErrCatcher extends Logger:
	var count := 0
	var first := ""

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			_error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		count += 1
		if first == "":
			first = "%s:%d %s %s" % [file, line, code, rationale]

	func _log_message(_message: String, _error: bool) -> void:
		pass


func run() -> void:
	var dir := "user://lumi/test/life_%d" % OS.get_process_id()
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
	if OS.get_environment("LUMI_LIFE_DEBUG") != "":
		mind.option_finished.connect(func(info: Dictionary) -> void: print("    fin : %s %s → %s %s (%.1f s) [%s d=%.2f stop=%.2f eta=%.1f]" % [info["type"], info["label"], info["status"], info["reason"], info["duration"], info["step"], info["goal_dist"], info["stop"], info["eta"]]))
	var catcher := ErrCatcher.new()
	OS.add_logger(catcher)
	var t_real := Time.get_ticks_msec()
	var sim := float(OS.get_environment("LUMI_LIFE_S")) if OS.get_environment("LUMI_LIFE_S") != "" else SIM_SECONDS
	var frames := int(sim * 60.0)
	var windows := 0
	var empty_windows := 0
	var last_count := 0
	for i in frames:
		if i % 30 == 0:
			# La caméra (le propriétaire) suit Lumi de loin, comme le ferait CameraRig.
			var p: Vector3 = creature.global_position
			mind.set_owner_view(p + Vector3(0.0, 2.5, 5.0))
		await process_frame
		store.tick(1.0 / 60.0)
		if (i + 1) % int(WINDOW * 60.0) == 0:
			var st: Dictionary = mind.stats()
			var n := int(st["evaluations"]) + int(st["decisions"])
			windows += 1
			if n == last_count:
				empty_windows += 1
			last_count = n
	var real_s := (Time.get_ticks_msec() - t_real) / 1000.0
	var s: Dictionary = mind.stats()
	var errs: PackedFloat32Array = s["errors"]
	var half := errs.size() / 2
	var e1 := 0.0
	var e2 := 0.0
	for k in errs.size():
		if k < half:
			e1 += errs[k]
		else:
			e2 += errs[k]
	e1 /= maxf(half, 1.0)
	e2 /= maxf(errs.size() - half, 1.0)
	print("  temps réel %.1f s pour %.0f s simulées" % [real_s, sim])
	print("  décisions : %d choix d'options, %d évaluations, %d interruptions ; fenêtres de 5 s sans décision : %d/%d"
		% [s["decisions"], s["evaluations"], s["interruptions"], empty_windows, windows])
	print("  options par type : %s" % [s["by_type"]])
	print("  issues (réussies, échouées, interrompues) : %s" % [s["outcomes"]])
	print("  distance %.1f m, instances touchées %d, gestes %d (échecs moteurs %d), sauts %d (réussis %d), concepts %d, carte %.1f %%"
		% [s["distance"], s["interacted"], s["actions"], s["motor_fails"], s["jumps"], s["jump_success"], s["concepts"], 100.0 * float(s["known_fraction"])])
	print("  erreur de prédiction des effets : 1re moitié %.4f → 2e moitié %.4f (%d gestes appris, %d entraînements)"
		% [e1, e2, errs.size(), s["trainings"]])
	print("  coût de l'esprit par image : moyenne %.3f ms, max %.2f ms ; perception %.3f ms/tick ; décision %.3f ms (max %.2f ms) ; cache %s"
		% [s["mean_frame_ms"], s["max_frame_ms"], s["mean_perception_ms"], s["mean_decision_ms"], s["max_decision_ms"], s["cache"]])
	print("  génération %.3f ms (max %.2f) ; frontières %.3f ms (max %.2f)" % [s["mean_generate_ms"], s["max_generate_ms"], s["mean_frontier_ms"], s["max_frontier_ms"]])
	var snap: Dictionary = mind.get_snapshot()
	print("  instantané : activité %s ; découvertes %s" % [snap.get("activity"), snap.get("recent_discoveries")])
	print("  moments : %s" % [snap.get("recent_events")])
	check(catcher.count == 0, "aucune erreur de script (%d ; %s)" % [catcher.count, catcher.first])
	check(empty_windows == 0, "M2 : au moins une décision par fenêtre de 5 s")
	check(int(s["decisions"]) + int(s["evaluations"]) >= int(sim / WINDOW), "M2 : ≥ 1 décision / 5 s en moyenne")
	check(int(s["types"]) >= 5, "M2 : ≥ 5 types d'options (%d)" % s["types"])
	check(float(s["distance"]) > 30.0, "Lumi s'est déplacé de plus de 30 m")
	check(int(s["interacted"]) >= 5, "interactions avec au moins 5 instances")
	check(errs.size() >= 20 and e2 < e1, "l'erreur de prédiction des effets baisse entre les deux moitiés")
	check(float(s["mean_frame_ms"]) < 2.0, "temps moyen de l'esprit par image < 2 ms")
	check(not store.recent_episodes(5).is_empty() and not store.experiences_for("", -1, 5).is_empty(), "épisodes et expériences en mémoire")
	# Dialogue : un nom appris pour l'objet d'attention, une requête du propriétaire.
	var focus: String = mind.held_key() if mind.held_key() != "" else mind.beliefs.focus_key
	if int(mind.beliefs.instance(focus).get("concept_id", -1)) < 0:
		# Pas d'objet d'attention catégorisé à cet instant : le dernier objet manipulé qui en a un.
		var best_t := -INF
		for k in mind.beliefs.instances:
			var inst: Dictionary = mind.beliefs.instances[k]
			if int(inst.get("concept_id", -1)) >= 0 and float(inst.get("last_interaction", -INF)) > best_t:
				best_t = float(inst.get("last_interaction", -INF))
				focus = str(k)
	mind.beliefs.set_focus(focus)
	var taught: Dictionary = mind.on_owner_message("c'est une pomme", {"intent": "teach_name", "intents": ["teach_name"],
		"name": "pomme", "slots": {"name": "pomme", "article": "une"}, "sentiment": 0.2}).get("taught", {})
	check(bool(taught.get("ok", false)) and "pomme" in mind.get_snapshot()["known_names"], "nom appris pour l'objet d'attention (%s)" % [taught])
	mind.on_owner_message("viens ici !", {"intent": "come_here", "intents": ["come_here"], "sentiment": 0.3})
	var got := false
	for k in 600:
		await process_frame
		if mind.current != null and mind.current.request == "come_here":
			got = true
			break
	check(got, "requête « viens » prise en compte : %s" % [mind.get_snapshot().get("reason", "")])
	# Sauvegarde puis relecture par un nouvel esprit.
	check(mind.save_to_store(), "état de l'esprit sauvegardé")
	var probe := PackedFloat32Array()
	probe.resize(32)
	probe[14 + 3] = 1.0
	var before: PackedFloat32Array = mind.effects.predict(probe)["mean"]
	var n_concepts: int = mind.beliefs.concepts.size()
	mind.enabled = false
	for k in 180:
		if not mind.is_busy():
			break
		await process_frame
	mind.teardown()
	var mind2 = load("res://src/mind/mind.gd").new()
	root.add_child(mind2)
	mind2.setup(world, creature, store)
	var after: PackedFloat32Array = mind2.effects.predict(probe)["mean"]
	check(mind2.beliefs.concepts.size() == n_concepts and after == before, "relecture : concepts et modèle d'effets identiques")
	check(mind2.beliefs.concepts.id_by_name("pomme") >= 0, "relecture : le nom appris est retrouvé")
	mind2.teardown()
	OS.remove_logger(catcher)
	mind.queue_free()
	mind2.queue_free()
	store.close()
	_rm(ProjectSettings.globalize_path(dir))


func _rm(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm(path.path_join(sub))
	DirAccess.remove_absolute(path)
