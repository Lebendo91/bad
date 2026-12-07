extends SceneTree
## Mesures de performance de LUMI (méthode et résultats : docs/reports/performances.md).
##
## À lancer depuis lumi/ ; options après « -- ». Les bases de mesure vivent sous
## user://lumi/test/perf/ (jamais la base de l'utilisateur) ; les réglages ne sont pas modifiés
## sur le disque (--quality ne change que la valeur en mémoire).
##
##   --mode=fps      premier lancement puis --seconds s de rendu réel : images/s, temps d'image,
##                   appels de dessin, coût de l'esprit, mémoire, 10 sauvegardes complètes.
##                     godot --path . -s res://tools/measure_perf.gd -- --mode=fps --seconds=60
##                   Linux sans écran : xvfb-run -a -s "-screen 0 1280x720x24" godot --path .
##                     --rendering-driver opengl3 --audio-driver Dummy -s res://tools/measure_perf.gd -- …
##   --mode=life     longue vie accélérée sans fenêtre (60 i/s fixes, plus vite que le temps réel) :
##                     godot --headless --path . --audio-driver Dummy --fixed-fps 60 \
##                       -s res://tools/measure_perf.gd -- --mode=life --minutes=30 --db=vie
##   --mode=absence  relance de la même base après --days jours d'absence (0 = relance ordinaire) :
##                   démarrage avec vie hors ligne, 10 sauvegardes, taille de la base.
##   --mode=stress   écritures continues (expériences + sauvegardes complètes) jusqu'à être tué ;
##                   chaque validation est notée dans --marker=<fichier> (essai « kill -9 »).
##   --mode=verify   rouvre la base après le kill : ouverture sans restauration, intégrité, données
##                   présentes jusqu'à la dernière validation notée dans --marker.
##   --mode=llm      PC cible avec un modèle installé (tools/setup_llm.ps1) : démarrage du serveur
##                   de langage et temps de --prompts réponses (6 au plus).
##                     godot --path . -s res://tools/measure_perf.gd -- --mode=llm --prompts=6
## Autres options : --db=<nom> (sous user://lumi/test/perf/), --quality=low|medium|high (sinon
## automatique), --uncapped (ni limite d'images/s ni synchronisation verticale),
## --out=<fichier.json> (défaut : user://lumi/test/perf/<mode>.json).
## Code de sortie : 0 réussi, 1 échec, 2 modèle de langage indisponible (--mode=llm).

const ROOT_DIR := "user://lumi/test/perf"
const STRESS_VERB := "mesure"
const TABLES := ["episodes", "experiences", "concepts", "instances", "places", "skills", "skill_attempts",
	"social", "messages", "journal", "metrics", "snapshots"]
const PROMPTS := ["Bonjour Lumi !", "Qu'est-ce que tu fais ?", "Tu as faim ?",
	"Qu'as-tu découvert aujourd'hui ?", "Tu te souviens de l'étang ?", "Tu es content ?"]
const MB := 1048576.0

var opts := {}
var mode := "fps"
var main = null
var res := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var kv := a.substr(2).split("=", true, 1)
			opts[kv[0]] = kv[1] if kv.size() > 1 else "1"
	mode = str(opts.get("mode", "fps"))
	_start.call_deferred()


func _start() -> void:
	await process_frame   # autoloads prêts (Log, Config, SimClock, Events)
	res = {"mode": mode, "date_utc": Time.get_datetime_string_from_system(true),
		"engine": str(Engine.get_version_info().get("string", "")), "os": OS.get_name(),
		"cpu": OS.get_processor_name(), "threads": OS.get_processor_count(),
		"display": DisplayServer.get_name(), "adapter": RenderingServer.get_video_adapter_name(),
		"args": " ".join(OS.get_cmdline_args())}
	var code := 1
	match mode:
		"fps":
			code = await _mode_fps()
		"life":
			code = await _mode_life()
		"absence":
			code = await _mode_absence()
		"stress":
			code = await _mode_stress()
		"verify":
			code = _mode_verify()
		"llm":
			code = await _mode_llm()
		_:
			printerr("[mesure] mode inconnu : %s" % mode)
	res["exit_code"] = code
	_write_result()
	quit(code)


# --- Modes --------------------------------------------------------------------------------------

func _mode_fps() -> int:
	var db := _db_path("fps")
	_clear_dir(db.get_base_dir())
	if not await _boot(db):
		return 1
	if opts.has("uncapped"):
		Engine.max_fps = 0
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	res["max_fps"] = Engine.max_fps
	res["vsync_mode"] = DisplayServer.window_get_vsync_mode()
	res["window"] = str(root.size)
	res["render_scale"] = root.scaling_3d_scale
	await _wait(2.0)   # fondu de l'écran de chargement, premières compilations de shaders
	var secs := float(opts.get("seconds", "60"))
	print("[mesure] %.0f s de rendu (qualité %s, max_fps %d)…" % [secs, main.quality_name, Engine.max_fps])
	res["frames"] = await _sample(secs)
	res["mind"] = _mind_stats()
	res["memory"] = _memory()
	res["saves"] = await _saves(10)
	res["db"] = _db_info()
	main.request_quit()
	res["db_files"] = _db_files(db)
	_print_summary()
	return 0


func _mode_life() -> int:
	var db := _db_path("vie")
	_clear_dir(db.get_base_dir())
	if not await _boot(db):
		return 1
	var target := float(opts.get("minutes", "30")) * 60.0
	var game := 0.0
	var frames := 0
	var next_report := 300.0
	var t0 := Time.get_ticks_msec()
	while game < target:
		await process_frame
		game += root.get_process_delta_time()
		frames += 1
		if game >= next_report:
			next_report += 300.0
			var st := _mind_stats()
			print("[mesure] vie : %.0f min de jeu en %.0f s réelles, %d décisions, base %.2f Mo" % [game / 60.0,
				(Time.get_ticks_msec() - t0) / 1000.0, int(st.get("decisions", 0)), main.store.db.size_bytes() / MB])
	var real_s := (Time.get_ticks_msec() - t0) / 1000.0
	res["life"] = {"game_s": game, "real_s": real_s, "frames": frames, "speedup": game / maxf(real_s, 0.001)}
	res["mind"] = _mind_stats()
	res["memory"] = _memory()
	res["db"] = _db_info()
	res["saves"] = await _saves(10)
	main.request_quit()
	res["db_files"] = _db_files(db)
	_print_summary()
	return 0


func _mode_absence() -> int:
	var db := _db_path("vie")
	if not FileAccess.file_exists(db):
		printerr("[mesure] base absente : %s (lancer d'abord --mode=life)" % db)
		return 1
	var days := float(opts.get("days", "7"))
	res["db_files_before"] = _db_files(db)
	if days > 0.0:
		# Absence simulée : la dernière sauvegarde est datée de « days » jours plus tôt.
		var st := MemoryStore.new()
		if not st.open(db):
			return 1
		st.meta_set(Persistence.META_LAST_UNIX, Time.get_unix_time_from_system() - days * 86400.0)
		st.close()
	res["absence_days"] = days
	if not await _boot(db):
		return 1
	res["offline"] = {"simulated_s": main.persistence.offline.get("elapsed", 0.0),
		"meals": (main.persistence.offline.get("meals", []) as Array).size(),
		"episodes": (main.persistence.offline.get("episodes", []) as Array).size(),
		"journal": (main.persistence.offline.get("journal", []) as Array).size(),
		"summary": str(main.persistence.info.get("summary", ""))}
	await _wait(1.0)
	res["memory"] = _memory()
	res["db"] = _db_info()
	res["saves"] = await _saves(10)
	var tb := Time.get_ticks_usec()
	var backup: String = main.store.db.backup("mesure")
	res["backup_ms"] = (Time.get_ticks_usec() - tb) / 1000.0 if backup != "" else -1.0
	main.request_quit()
	res["db_files"] = _db_files(db)
	_print_summary()
	return 0


func _mode_stress() -> int:
	var db := _db_path("kill")
	var marker := str(opts.get("marker", ""))
	if marker.is_empty():
		printerr("[mesure] --marker=<fichier> requis")
		return 1
	if not await _boot(db):
		return 1
	var store = main.store
	var rows: Array = store.db.query("SELECT count(*) AS n FROM experiences WHERE verb = ?;", [STRESS_VERB])
	var n := int(rows[0]["n"]) if not rows.is_empty() else 0
	var f := FileAccess.open(marker, FileAccess.WRITE)
	if f == null:
		printerr("[mesure] marqueur impossible à écrire : %s" % marker)
		return 1
	var batch := int(opts.get("batch", "200"))
	var secs := float(opts.get("seconds", "0"))   # 0 : jusqu'à être tué
	var t0 := Time.get_ticks_usec()
	var busy := 0
	var loops := 0
	print("[mesure] écritures continues sur %s (%d expériences déjà là)" % [db, n])
	while secs <= 0.0 or Time.get_ticks_usec() - t0 < int(secs * 1000000.0):
		var tw := Time.get_ticks_usec()
		for i in batch:
			store.add_experience({"verb": STRESS_VERB, "context": {"n": n + i + 1}, "effects": [0.1, 0.2, 0.3],
				"surprise": 0.5})
		if store.flush():
			n += batch
		if loops % 4 == 0:
			main.persistence.save_all("mesure")
		busy += Time.get_ticks_usec() - tw
		# Noté APRÈS validation : tout ce qui figure ici doit survivre à un kill -9.
		f.store_line("%d %d" % [main.persistence.save_count, n])
		f.flush()
		loops += 1
		if loops % 25 == 0:
			print("[mesure] écritures : %d tours, %d expériences, %d sauvegardes, %.0f %% du temps en écriture" % [
				loops, n, main.persistence.save_count, 100.0 * busy / maxf(Time.get_ticks_usec() - t0, 1.0)])
		await process_frame
	f.close()
	main.request_quit()
	return 0


func _mode_verify() -> int:
	var db := _db_path("kill")
	var last := _last_marker(str(opts.get("marker", "")))
	var st := MemoryStore.new()
	var v := {"marker": last, "opened": st.open(db), "recovery": "", "integrity": false, "save_count": -1, "experiences": -1}
	v["recovery"] = st.db.last_recovery
	if v["opened"]:
		v["integrity"] = st.db.integrity_ok()
		v["integrity_report"] = Array(st.db.last_integrity_report)
		v["save_count"] = int(st.meta_get(Persistence.META_SAVE_COUNT, 0))
		var rows: Array = st.db.query("SELECT count(*) AS n FROM experiences WHERE verb = ?;", [STRESS_VERB])
		v["experiences"] = int(rows[0]["n"]) if not rows.is_empty() else -1
		# Instantanés relisibles (monde, créature, esprit, horloge).
		var snaps := 0
		for sn in [Persistence.SNAP_WORLD, Persistence.SNAP_CREATURE, Persistence.SNAP_MIND, Persistence.SNAP_CLOCK]:
			snaps += 1 if not st.load_snapshot(sn).is_empty() else 0
		v["snapshots"] = snaps
		st.close()
	var ok: bool = v["opened"] and v["recovery"] == "" and v["integrity"] and last.size() == 2 \
		and int(v["save_count"]) >= last[0] and int(v["experiences"]) >= last[1] and int(v.get("snapshots", 0)) == 4
	v["ok"] = ok
	res["verify"] = v
	print("[mesure] vérification %s : ouverture %s, restauration « %s », intégrité %s, instantanés %d/4, sauvegardes %d (marqueur %s), expériences %d (marqueur %s)" % [
		"OK" if ok else "ÉCHEC", v["opened"], v["recovery"], v["integrity"], int(v.get("snapshots", 0)), v["save_count"],
		str(last[0]) if last.size() == 2 else "?", v["experiences"], str(last[1]) if last.size() == 2 else "?"])
	return 0 if ok else 1


func _mode_llm() -> int:
	var db := _db_path("llm")
	_clear_dir(db.get_base_dir())
	if not await _boot(db, true):
		return 1
	var dlg = main.dialogue
	var t_wait := Time.get_ticks_msec()
	var deadline := t_wait + 300000
	while Time.get_ticks_msec() < deadline and not (str(dlg.llm_status().get("state", "")) in ["ready", "unavailable", "disabled"]):
		await process_frame
	var status: Dictionary = dlg.llm_status()
	res["llm_status"] = status
	res["llm_ready_after_boot_ms"] = Time.get_ticks_msec() - t_wait
	if str(status.get("state", "")) != "ready":
		printerr("[mesure] modèle de langage indisponible : %s" % status.get("reason", "délai dépassé"))
		main.request_quit()
		return 2
	# Laisser finir la requête d'échauffement envoyée au démarrage.
	var t_warm := Time.get_ticks_msec()
	while dlg.client.is_busy() and Time.get_ticks_msec() < t_warm + 180000:
		await process_frame
	res["llm_warmup_ms"] = Time.get_ticks_msec() - t_warm
	var times := PackedFloat32Array()
	var replies := []
	for i in clampi(int(opts.get("prompts", "6")), 1, PROMPTS.size()):
		var got := []
		var cb := func(text: String, source: String) -> void: got.append([text, source])
		dlg.replied.connect(cb)
		var t0 := Time.get_ticks_usec()
		dlg.send(PROMPTS[i])
		var lim := Time.get_ticks_msec() + 180000
		while got.is_empty() and Time.get_ticks_msec() < lim:
			await process_frame
		dlg.replied.disconnect(cb)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		var src: String = str(got[0][1]) if not got.is_empty() else "aucune"
		if src == "llm":
			times.append(ms)
		replies.append({"prompt": PROMPTS[i], "ms": ms, "source": src, "text": str(got[0][0]) if not got.is_empty() else ""})
		print("[mesure] « %s » → %.0f ms (%s)" % [PROMPTS[i], ms, src])
		await _wait(1.5)
	res["llm_replies"] = replies
	res["llm_reply_ms"] = _summ(times)
	res["memory"] = _memory()
	main.request_quit()
	return 0


# --- Démarrage et échantillonnage ------------------------------------------------------------------

## Démarre l'application complète (scenes/main.tscn) sur la base donnée et note les temps.
func _boot(db: String, llm := false) -> bool:
	var q := str(opts.get("quality", ""))
	if q in ["low", "medium", "high"]:
		root.get_node("Config").set_value("graphics", "quality", q)   # en mémoire seulement
	var engine_ms := Time.get_ticks_msec()
	var t_booted := [0]
	var t0 := Time.get_ticks_usec()
	main = load("res://scenes/main.tscn").instantiate()
	main.db_path = db
	main.use_llm = llm
	main.quit_on_close = false
	main.booted.connect(func() -> void: t_booted[0] = Time.get_ticks_usec())
	root.add_child(main)
	var deadline := Time.get_ticks_msec() + 600000
	while not main.booted_ok and Time.get_ticks_msec() < deadline:
		await process_frame
	if not main.booted_ok:
		printerr("[mesure] l'application n'a pas démarré")
		return false
	res["boot"] = {"engine_ready_ms": engine_ms, "main_to_booted_ms": (t_booted[0] - t0) / 1000.0,
		"process_to_booted_ms": t_booted[0] / 1000.0, "quality": main.quality_name,
		"first_launch": main.persistence.first_launch, "simulated_offline_s": float(main.persistence.info.get("simulated", 0.0))}
	print("[mesure] réveillé : %.0f ms depuis le lancement du processus (dont %.0f ms d'application), qualité %s" % [
		res["boot"]["process_to_booted_ms"], res["boot"]["main_to_booted_ms"], main.quality_name])
	return true


func _sample(seconds: float) -> Dictionary:
	var dts := PackedFloat32Array()
	var draws := PackedFloat32Array()
	var prims := PackedFloat32Array()
	var objs := PackedFloat32Array()
	var proc := PackedFloat32Array()
	var t0 := Time.get_ticks_usec()
	var prev := t0
	while Time.get_ticks_usec() - t0 < int(seconds * 1000000.0):
		await process_frame
		var now := Time.get_ticks_usec()
		dts.append((now - prev) / 1000.0)
		prev = now
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		prims.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		objs.append(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
		proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	var el := (Time.get_ticks_usec() - t0) / 1000000.0
	var slow := 0
	for d in dts:
		if d > 50.0:
			slow += 1
	return {"seconds": el, "frames": dts.size(), "fps": dts.size() / maxf(el, 0.001), "frame_ms": _summ(dts),
		"frames_over_50ms": slow, "process_ms": _summ(proc), "draw_calls": _summ(draws),
		"primitives": _summ(prims), "objects": _summ(objs)}


func _saves(n: int) -> Dictionary:
	var ms := PackedFloat32Array()
	for i in n:
		await process_frame
		if main.persistence.save_all("mesure"):
			ms.append(main.persistence.last_save_ms)
	var d := _summ(ms)
	d["ok"] = ms.size()
	d["n"] = n
	return d


func _mind_stats() -> Dictionary:
	var out := {}
	if main == null or main.mind == null or not main.mind.has_method("stats"):
		return out
	var st: Dictionary = main.mind.stats()
	for k in st:
		if st[k] is int or st[k] is float:
			out[k] = st[k]
	return out


func _memory() -> Dictionary:
	var m := {"static_mb": OS.get_static_memory_usage() / MB, "static_peak_mb": OS.get_static_memory_peak_usage() / MB,
		"video_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / MB,
		"texture_mb": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / MB,
		"buffer_mb": Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / MB,
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)}
	# Mémoire du processus (Linux) : résidente et pic résident, pilote graphique compris.
	var f: FileAccess = FileAccess.open("/proc/self/status", FileAccess.READ) if OS.get_name() == "Linux" else null
	if f != null:
		while not f.eof_reached():
			var line := f.get_line()
			for key in ["VmRSS", "VmHWM"]:
				if line.begins_with(key + ":"):
					m[key.to_lower() + "_mb"] = float(line.split(":")[1].strip_edges().split(" ")[0]) / 1024.0
	return m


func _db_info() -> Dictionary:
	var store = main.store if main != null else null
	if store == null or not store.is_open():
		return {}
	store.flush()
	var rows := {}
	for t in TABLES:
		var r: Array = store.db.query("SELECT count(*) AS n FROM %s;" % t)
		rows[t] = int(r[0]["n"]) if not r.is_empty() else -1
	var snaps := {}
	for r in store.db.query("SELECT name, length(data) AS n FROM snapshots;"):
		snaps[str(r["name"])] = int(r["n"])
	var pc: Array = store.db.query("PRAGMA page_count;")
	var fl: Array = store.db.query("PRAGMA freelist_count;")
	return {"rows": rows, "snapshot_bytes": snaps, "size_mb": store.db.size_bytes() / MB,
		"pages": int(pc[0].values()[0]) if not pc.is_empty() else -1,
		"free_pages": int(fl[0].values()[0]) if not fl.is_empty() else -1}


func _db_files(db: String) -> Dictionary:
	var p := ProjectSettings.globalize_path(db)
	var out := {}
	for suffix in ["", "-wal", "-shm"]:
		out["db" + suffix] = _file_size(p + suffix) / MB
	var bdir := p.get_base_dir().path_join("backups")
	var files := DirAccess.get_files_at(bdir) if DirAccess.dir_exists_absolute(bdir) else PackedStringArray()
	var total := 0
	for f in files:
		total += _file_size(bdir.path_join(f))
	out["backups_mb"] = total / MB
	out["backups_count"] = files.size()
	return out


# --- Outils -----------------------------------------------------------------------------------------

func _db_path(default_name: String) -> String:
	var name := str(opts.get("db", default_name)).trim_suffix("/lumi.db")
	if not LumiDB.is_safe_path(ROOT_DIR.path_join(name).path_join("lumi.db")):
		name = default_name
	return ROOT_DIR.path_join(name).path_join("lumi.db")


func _wait(s: float) -> void:
	await create_timer(s).timeout


static func _summ(a: PackedFloat32Array) -> Dictionary:
	if a.is_empty():
		return {"mean": 0.0, "p50": 0.0, "p95": 0.0, "p99": 0.0, "max": 0.0, "min": 0.0}
	var s := a.duplicate()
	s.sort()
	var total := 0.0
	for x in s:
		total += x
	var at := func(p: float) -> float: return s[clampi(int(round(p * (s.size() - 1))), 0, s.size() - 1)]
	return {"mean": total / s.size(), "p50": at.call(0.5), "p95": at.call(0.95), "p99": at.call(0.99),
		"max": s[s.size() - 1], "min": s[0]}


static func _file_size(p: String) -> int:
	if not FileAccess.file_exists(p):
		return 0
	var f := FileAccess.open(p, FileAccess.READ)
	return f.get_length() if f != null else 0


## Dernière ligne complète « sauvegardes expériences » du marqueur ([] si aucune).
static func _last_marker(p: String) -> Array:
	if p.is_empty() or not FileAccess.file_exists(p):
		return []
	var txt := FileAccess.get_file_as_string(p)
	var lines := txt.split("\n")
	if not txt.ends_with("\n"):
		lines.remove_at(lines.size() - 1)   # ligne coupée par le kill
	for i in range(lines.size() - 1, -1, -1):
		var parts := lines[i].strip_edges().split(" ")
		if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
			return [int(parts[0]), int(parts[1])]
	return []


func _clear_dir(dir: String) -> void:
	var abs_dir := ProjectSettings.globalize_path(dir)
	if not dir.begins_with(ROOT_DIR) or not DirAccess.dir_exists_absolute(abs_dir):
		return
	for sub in DirAccess.get_directories_at(abs_dir):
		_clear_dir(dir.path_join(sub))
	for f in DirAccess.get_files_at(abs_dir):
		DirAccess.remove_absolute(abs_dir.path_join(f))


func _write_result() -> void:
	var out := str(opts.get("out", ROOT_DIR.path_join(mode + ".json")))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out.get_base_dir()))
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(res, "  ", false))
		f.close()
		print("[mesure] résultats : %s" % ProjectSettings.globalize_path(out))


func _print_summary() -> void:
	var b: Dictionary = res.get("boot", {})
	var fr: Dictionary = res.get("frames", {})
	var mi: Dictionary = res.get("mind", {})
	var me: Dictionary = res.get("memory", {})
	var sv: Dictionary = res.get("saves", {})
	var df: Dictionary = res.get("db_files", {})
	print("[mesure] démarrage %.0f ms (application %.0f ms) | qualité %s" % [b.get("process_to_booted_ms", 0.0),
		b.get("main_to_booted_ms", 0.0), b.get("quality", "?")])
	if not fr.is_empty():
		print("[mesure] %.1f i/s, image %.1f ms (p95 %.1f, max %.1f), appels de dessin %.0f" % [fr["fps"],
			fr["frame_ms"]["mean"], fr["frame_ms"]["p95"], fr["frame_ms"]["max"], fr["draw_calls"]["mean"]])
	print("[mesure] esprit %.3f ms/image (perception %.3f, décision %.3f ms), %d décisions" % [
		mi.get("mean_frame_ms", 0.0), mi.get("mean_perception_ms", 0.0), mi.get("mean_decision_ms", 0.0), mi.get("decisions", 0)])
	print("[mesure] mémoire statique %.0f Mo (pic %.0f), RSS %.0f Mo (pic %.0f), vidéo %.0f Mo" % [me.get("static_mb", 0.0),
		me.get("static_peak_mb", 0.0), me.get("vmrss_mb", 0.0), me.get("vmhwm_mb", 0.0), me.get("video_mb", 0.0)])
	print("[mesure] save_all ×%d : moyenne %.1f ms, max %.1f ms | base %.2f Mo + WAL %.2f Mo, copies %.2f Mo (%d)" % [
		sv.get("ok", 0), sv.get("mean", 0.0), sv.get("max", 0.0), df.get("db", 0.0), df.get("db-wal", 0.0),
		df.get("backups_mb", 0.0), df.get("backups_count", 0)])
