extends Node
## Aperçu de l'application complète : démarre scenes/main.tscn sur une base jetable (premier
## lancement), puis capture tests/out/app_jour.png (11 h), app_chat.png (un échange affiché),
## app_etude.png (carnet d'étude F1) et app_nuit.png (horloge à 22 h 30). Réponses de repli (sans serveur de langage).
##
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 \
##       --audio-driver Dummy res://scenes/preview_app.tscn

const OUT_DIR := "res://tests/out"
const DB_DIR := "user://lumi/test/preview_app"

var main


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_clear(ProjectSettings.globalize_path(DB_DIR))
	main = load("res://scenes/main.tscn").instantiate()
	main.db_path = DB_DIR + "/lumi.db"
	main.use_llm = false
	main.quit_on_close = false
	add_child(main)
	_run()


func _run() -> void:
	# Garde-fou : ne jamais rester bloqué (xvfb, pilote logiciel).
	get_tree().create_timer(300.0).timeout.connect(get_tree().quit.bind(1))
	while not main.booted_ok:
		await get_tree().process_frame
	var clock := get_node("/root/SimClock")
	var day0: float = floor(float(clock.world_time) / 86400.0) * 86400.0
	clock.set_world_time(day0 + 11.0 * 3600.0)
	await _wait(5.0)
	await _shot("app_jour.png")
	main.dialogue.send("Coucou Lumi ! Qu'est-ce que tu fais ?")
	await get_node("/root/Events").lumi_said
	await _wait(1.8)
	await _shot("app_chat.png")
	main.insight.toggle()
	await _wait(1.2)
	await _shot("app_etude.png")
	main.insight.toggle()
	clock.set_world_time(day0 + 22.5 * 3600.0)
	await _wait(4.0)
	await _shot("app_nuit.png")
	main.request_quit()
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(OUT_DIR.path_join(file))
	img.save_png(path)
	print("[aperçu] %s (%s, %d appels de dessin ; caméra %s, Lumi %s)" % [path, get_node("/root/SimClock").clock_text(),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		main.camera_rig.camera.global_position.snappedf(0.1), main.creature.global_position.snappedf(0.1)])


func _clear(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_clear(path.path_join(sub))
