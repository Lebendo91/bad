extends Node3D
## Aperçu du monde : construit le monde, le photographie depuis six points de vue fixes (de
## jour, puis de nuit si DayNight existe) avec le post-traitement papier, et enregistre des
## PNG dans tests/out/. Affiche le nombre d'appels de dessin de chaque vue.
##
## xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 \
##     --audio-driver Dummy res://scenes/preview_world.tscn

## [nom, position de la caméra, point regardé]
const VIEWS := [
	["nid", Vector3(4.5, 2.6, 0.5), Vector3(0.0, 0.7, 7.6)],
	["prairie", Vector3(-2.0, 3.6, 0.5), Vector3(0.5, 0.4, -16.0)],
	["etang", Vector3(13.0, 4.2, 19.0), Vector3(27.0, 0.0, 29.0)],
	["bois", Vector3(-19.5, 2.6, 4.5), Vector3(-31.0, 1.2, 0.5)],
	["jardin", Vector3(23.5, 4.2, -11.5), Vector3(37.0, 0.6, -10.0)],
	["colline", Vector3(5.5, 5.8, -33.5), Vector3(-2.0, 3.4, -43.5)],
]
const OUT_DIR := "res://tests/out"

var world
var cam: Camera3D
var paper: NoiseTexture2D


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	world = load("res://src/world/world.gd").new()
	add_child(world)
	world.build(Config.QUALITY_PRESETS["medium"])
	if world.day_night == null:
		# Sans DayNight (pas encore écrit) : fond crème de la brume, comme le ciel de jour.
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.968, 0.945, 0.89)
		var we := WorldEnvironment.new()
		we.environment = env
		add_child(we)
	cam = Camera3D.new()
	cam.fov = 50.0
	cam.near = 0.1
	cam.far = 140.0
	add_child(cam)
	cam.current = true
	var layer := CanvasLayer.new()
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/render/shaders/paper_post.gdshader")
	paper = NoiseTexture2D.new()
	paper.width = 512
	paper.height = 512
	paper.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.06
	fn.fractal_octaves = 4
	paper.noise = fn
	mat.set_shader_parameter("paper_tex", paper)
	rect.material = mat
	layer.add_child(rect)
	_run.call_deferred()


func _run() -> void:
	# Garde-fou : ne jamais rester bloqué (xvfb, pilote logiciel).
	get_tree().create_timer(240.0).timeout.connect(get_tree().quit.bind(1))
	for i in 30:
		await get_tree().process_frame
	await _shoot_all("jour", 11.0)
	if world.day_night != null and world.day_night.has_method("force_hours"):
		await _shoot_all("nuit", 23.0)
		world.day_night.force_hours(-1.0)
	get_tree().quit()


func _shoot_all(tag: String, hours: float) -> void:
	if world.day_night != null and world.day_night.has_method("force_hours"):
		world.day_night.force_hours(hours)
	for v in VIEWS:
		cam.look_at_from_position(v[1], v[2])
		world.set_camera_position(cam.global_position)
		for i in 10:
			await get_tree().process_frame
		var dc := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		var img := get_viewport().get_texture().get_image()
		var path := "%s/world_%s_%s.png" % [OUT_DIR, v[0], tag]
		img.save_png(ProjectSettings.globalize_path(path))
		print("[aperçu] %s (%s) : %d appels de dessin -> %s" % [v[0], tag, dc, path])
