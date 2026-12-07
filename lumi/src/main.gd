extends Node3D
## Assemblage de LUMI (architecture §3) : réglages → mémoire → monde → horloge et vie hors
## ligne → corps → caméra → esprit → dialogue et interface → papier → audio.
##
## Écran de chargement sobre (« Lumi se réveille… »), aucune interface de jeu classique : une
## petite fenêtre de discussion, la bulle de parole et le carnet d'étude (F1, masqué).
## Fermeture : sauvegarde complète puis sortie (auto_accept_quit = false). La saisie dans la
## discussion ne pilote pas la caméra : le champ consomme les touches, la caméra ne lit que les
## entrées non traitées (vérifié par tests/unit/test_main_boot.gd).
## Arguments utilisateur (après « -- ») : --db=<chemin sous user://lumi/> (tests),
## --no-llm (réponses de repli seulement, sans serveur de langage).

signal booted()

const MIND_PATH := "res://src/mind/mind.gd"
const PAPER_SHADER := "res://src/render/shaders/paper_post.gdshader"

var db_path := ""                   ## vide : --db=<chemin>, sinon user://lumi/lumi.db
var use_llm := true
var quit_on_close := true           ## false dans les tests : sauvegarde sans quitter
var booted_ok := false
var quality := {}
var quality_name := ""

var store: MemoryStore
var world: World
var creature: Creature
var camera_rig: CameraRig
var persistence: Persistence
var mind = null                     ## Mind (chargé par chemin : facultatif)
var dialogue: Dialogue
var chat: ChatPanel
var bubble: SpeechBubble
var insight: InsightPanel
var babble: Babble
var paper_mat: ShaderMaterial

var _loading: CanvasLayer
var _quitting := false


func _ready() -> void:
	get_tree().auto_accept_quit = false
	_parse_args()
	_show_loading()
	_boot()


func _parse_args() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--db=") and db_path.is_empty():
			db_path = a.trim_prefix("--db=")
		elif a == "--no-llm":
			use_llm = false
	if db_path.is_empty():
		db_path = LumiDB.DEFAULT_PATH


func _boot() -> void:
	# Deux images pour afficher l'écran de chargement avant le travail synchrone.
	await get_tree().process_frame
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	_apply_quality()
	store = MemoryStore.new()
	if not store.open(db_path):
		Log.error("main", "mémoire indisponible (%s) : Lumi vivra sans souvenirs durables" % db_path)
	world = World.new()
	world.name = "World"
	add_child(world)
	world.build(quality)
	persistence = Persistence.new(store)
	add_child(persistence)
	persistence.restore(world)
	creature = Creature.new()
	creature.name = "Lumi"
	world.add_child(creature)
	creature.setup(world)
	persistence.apply_creature_pose(creature)
	camera_rig = CameraRig.new()
	add_child(camera_rig)
	camera_rig.setup(creature, world)
	camera_rig.camera.current = true
	camera_rig.camera.far = float(quality.get("view_far", 140.0))
	_setup_mind()
	_setup_dialogue_and_ui()
	_setup_paper()
	if world.ambience != null and world.ambience.has_method("set_listener"):
		world.ambience.set_listener(camera_rig.camera)
	persistence.setup(world, creature, mind)
	if persistence.first_launch:
		persistence.save_all("premier lancement")
	elif not persistence.offline.is_empty():
		persistence.save_all("retour")
	booted_ok = true
	Log.info("main", "Lumi est réveillé en %d ms (qualité %s, %s)" % [Time.get_ticks_msec() - t0, quality_name,
		"premier lancement" if persistence.first_launch else "souvenirs restaurés"])
	_hide_loading()
	booted.emit()


## Préréglage : « auto » → GPU intégré Intel = moyen, rendu logiciel = bas (Config.detect_quality).
func _apply_quality() -> void:
	quality_name = Config.quality_name()
	quality = (Config.quality() as Dictionary).duplicate()
	var vp := get_viewport()
	vp.scaling_3d_scale = clampf(float(quality.get("render_scale", 1.0)), 0.5, 1.0)
	vp.msaa_3d = clampi(int(quality.get("msaa", 0)), 0, 2) as Viewport.MSAA
	if DisplayServer.get_name() != "headless":
		Engine.max_fps = int(quality.get("max_fps", 60))
	RenderingServer.global_shader_parameter_set("lumi_fog_far", float(quality.get("fog_far", 95.0)))


func _setup_mind() -> void:
	if not ResourceLoader.exists(MIND_PATH):
		Log.warn("main", "esprit absent : Lumi reste immobile")
		return
	var scr = load(MIND_PATH)
	if scr == null or not (scr is Script) or not scr.can_instantiate():
		Log.error("main", "esprit indisponible (erreur de script)")
		return
	mind = scr.new()
	mind.name = "Mind"
	add_child(mind)
	mind.setup(world, creature, store)
	# L'esprit s'est rechargé tel qu'à la sauvegarde ; on applique l'état après la vie hors ligne.
	if not persistence.offline.is_empty() and not persistence.mind_state.is_empty() and mind.has_method("from_save"):
		mind.from_save(persistence.mind_state)


func _setup_dialogue_and_ui() -> void:
	dialogue = Dialogue.new()
	dialogue.name = "Dialogue"
	dialogue.auto_start = use_llm
	add_child(dialogue)
	if not use_llm:
		dialogue.start_llm({"backend": "none"})
	dialogue.setup(mind, store, _memories)
	var ui := CanvasLayer.new()
	ui.name = "UI"
	ui.layer = 2
	add_child(ui)
	chat = ChatPanel.new()
	ui.add_child(chat)
	chat.bind(dialogue)
	var summary := str(persistence.info.get("summary", ""))
	if not summary.is_empty() and float(persistence.info.get("simulated", 0.0)) >= 1800.0:
		chat.add_message("note", summary, false)
	bubble = SpeechBubble.new()
	ui.add_child(bubble)
	bubble.setup(creature, camera_rig.camera)
	insight = InsightPanel.new()
	ui.add_child(insight)
	insight.setup(mind, store, dialogue.language)
	babble = Babble.new()
	babble.name = "Babble"
	babble.mouth_target = creature
	add_child(babble)


## Couche papier plein écran sur le monde 3D (l'interface est dessinée au-dessus).
func _setup_paper() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Paper"
	layer.layer = 1
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	paper_mat = ShaderMaterial.new()
	paper_mat.shader = load(PAPER_SHADER)
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.06
	fn.fractal_octaves = 4
	tex.noise = fn
	paper_mat.set_shader_parameter("paper_tex", tex)
	rect.material = paper_mat
	layer.add_child(rect)


func _process(delta: float) -> void:
	if store != null and store.is_open():
		store.tick(delta)
	if not booted_ok:
		return
	if paper_mat != null:
		paper_mat.set_shader_parameter("night", world.night())
	if mind != null and mind.has_method("set_owner_view"):
		mind.set_owner_view(camera_rig.camera.global_position)


## Souvenirs pour le dialogue : épisodes contenant un mot de la question, sinon les plus récents.
func _memories(query: String, n: int) -> Array[String]:
	var out: Array[String] = []
	if store == null or not store.is_open():
		return out
	var eps: Array = []
	for w in query.to_lower().replace("'", " ").replace("’", " ").split(" ", false):
		if w.length() >= 4:
			eps.append_array(store.episodes_with(w.trim_suffix("?").trim_suffix("!"), n))
	if eps.is_empty():
		eps = store.recent_episodes(n)
	for ep in eps:
		var s := str(ep.get("summary", "")).strip_edges()
		if bool(ep.get("simulated", false)) and not s.contains("simulé"):
			s += " (résumé simulé)"
		if s != "" and not s in out:
			out.append(s)
		if out.size() >= n:
			break
	return out


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		request_quit()


## Sauvegarde complète, fermeture de la base, puis sortie (sauf quit_on_close = false).
func request_quit() -> bool:
	if _quitting:
		return false
	_quitting = true
	var ok := false
	if persistence != null:
		ok = persistence.shutdown()
	elif store != null:
		store.close()
	_silence_audio()
	if quit_on_close:
		get_tree().quit()
	return ok


## Un lecteur audio libéré en pleine lecture laisse son flux et sa lecture au serveur audio
## (fuites ObjectDB à la sortie) : plus rien ne relance de son, tout est arrêté, et le fil audio
## a le temps de relâcher ses lectures (deux cycles de mixage) avant la fin du processus.
func _silence_audio() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED
	var players: Array[Node] = find_children("*", "AudioStreamPlayer", true, false)
	players.append_array(find_children("*", "AudioStreamPlayer3D", true, false))
	for p in players:
		p.stop()
	if not players.is_empty():
		OS.delay_msec(60)


func _show_loading() -> void:
	_loading = CanvasLayer.new()
	_loading.name = "Loading"
	_loading.layer = 10
	add_child(_loading)
	var bg := ColorRect.new()
	bg.color = LumiTheme.PAPER
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading.add_child(bg)
	var label := Label.new()
	label.text = "Lumi se réveille…"
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", LumiTheme.font())
	label.add_theme_font_size_override("font_size", 30)
	label.add_theme_color_override("font_color", Color(LumiTheme.INK, 0.85))
	bg.add_child(label)


func _hide_loading() -> void:
	if _loading == null:
		return
	var bg := _loading.get_child(0) as CanvasItem
	var tw := create_tween()
	tw.tween_property(bg, "modulate:a", 0.0, 0.9).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(_loading.queue_free)
	_loading = null
