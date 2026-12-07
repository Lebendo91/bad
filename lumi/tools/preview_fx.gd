extends Node3D
## Aperçu des effets et de la petite vie (outil de vérification visuelle) : une grenouille et un
## papillon en gros plan au bord de l'étang, une rangée de particules de chaque forme, de jour
## puis de nuit (lucioles, lanterne), sous le post-traitement papier. Captures PNG dans tests/out/.
## Lancement : xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3
##             --audio-driver Dummy res://scenes/preview_fx.tscn

const OUT_DIR := "res://tests/out"

var world
var dn
var fx
var amb
var cam: Camera3D
var post: ShaderMaterial


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	world = load("res://tests/lib/stub_world_fx.gd").new()
	add_child(world)
	world.build(true, false)
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40.0, 40.0)
	water.mesh = plane
	water.material_override = Mats.water(world.terrain.height_texture, Rect2(-64.0, -64.0, 128.0, 128.0), 0.0)
	world.add_child(water)
	water.global_position = Vector3(WorldLayout.POND.x, 0.0, WorldLayout.POND.y)
	dn = load("res://src/world/day_night.gd").new()
	world.add_child(dn)
	dn.setup(world)
	world.day_night = dn
	fx = load("res://src/world/fx_layer.gd").new()
	world.add_child(fx)
	world.fx = fx
	amb = load("res://src/world/ambient_life.gd").new()
	world.add_child(amb)
	amb.setup(world, {"ambient_life": 1.0})
	_build_post()
	_stage()
	_run.call_deferred()


## Cadrage : caméra sur la rive, face à l'étang, la grenouille au premier plan.
func _stage() -> void:
	var frog = amb._by_key["frog_0"]
	frog.state = "sit"
	frog.timer = 1000.0
	var fp: Vector3 = frog.pos
	var to_pond := Vector3(WorldLayout.POND.x - fp.x, 0.0, WorldLayout.POND.y - fp.z).normalized()
	var side := to_pond.cross(Vector3.UP).normalized()
	frog.yaw = atan2(to_pond.x, to_pond.z)
	frog.yaw_goal = frog.yaw
	cam = Camera3D.new()
	cam.fov = 50.0
	add_child(cam)
	var cpos := fp - to_pond * 1.25 + Vector3(0.0, 0.0, 0.0)
	cpos.y = world.terrain.height_at(cpos.x, cpos.z) + 0.55
	cam.global_position = cpos
	cam.look_at(fp + to_pond * 0.6 + Vector3(0.0, 0.12, 0.0), Vector3.UP)
	cam.current = true
	# Fleurs autour, papillon posé sur l'une d'elles.
	var kinds := ["daisy", "tulip", "poppy", "daisy", "lavender"]
	var flower = null
	for k in kinds.size():
		var p: Vector3 = fp + side * (0.35 + 0.16 * k) - to_pond * (0.2 + 0.12 * (k % 2))
		var e = world.add_prop(kinds[k], p.x, p.z, k)
		if k == 1:
			flower = e
	var b = amb._by_key["butterfly_0"]
	b.pos = flower.top_point() + Vector3(0.0, 0.03, 0.0)
	b.heading = atan2(-to_pond.z, -to_pond.x) + 0.9
	b.state = "rest"
	b.timer = 1000.0
	# Quelques lucioles dans le champ de vision pour la capture de nuit.
	for i in 6:
		amb._ff_anchor[i] = fp + to_pond * (1.2 + 0.5 * i) + side * (-1.5 + 0.6 * i) + Vector3(0.0, 0.5 + 0.1 * (i % 3), 0.0)


func _showcase() -> void:
	# Rangée figée des six formes, dans le haut de l'image.
	var colors := [Color("f6e7c8"), Palette.PEACH, Color("d3ecf0"), Color("fffdf6"), Palette.BUTTER, Color("dff1f1")]
	var fwd := -cam.global_basis.z
	var right := cam.global_basis.x
	var up := cam.global_basis.y
	var origin := cam.global_position + fwd * 0.95 + up * 0.2
	for s in 6:
		var p: Vector3 = origin + right * (-0.45 + 0.18 * s)
		var i: int = fx._spawn(s, p, Vector3.ZERO, colors[s], 0.14, 0.14, 100.0, 0.0, -10.0)
		fx._landed[i] = 1
		fx._rot[i] = 0.25 if s == 1 else 0.0
	var fp: Vector3 = amb._by_key["frog_0"].pos
	var to_pond := (Vector3(WorldLayout.POND.x, 0.0, WorldLayout.POND.y) - Vector3(fp.x, 0.0, fp.z)).normalized()
	var water_p := fp + to_pond * 2.2
	water_p.y = 0.0
	fx.splash(water_p, 1.0)
	fx.puff(fp + right * -0.5 + Vector3(0.0, 0.1, 0.0), Color("f6e7c8"), 8)
	fx.leaves(fp + right * 0.9 + to_pond * 0.4, 10, 0.7)
	fx.seeds(fp + right * -0.9 + to_pond * 0.5 + Vector3(0.0, 0.3, 0.0), 10)
	fx.sparkle(fp + Vector3(0.0, 0.35, 0.0) + right * 0.35, 8)
	fx.drops(fp + right * 0.6 + Vector3(0.0, 0.6, 0.0), fp + right * 0.45 + to_pond * 0.3, 10)
	for k in 24:
		fx.step(1.0 / 60.0)
	fx.paused = true


func _run() -> void:
	dn.force_hours(10.5)
	await _frames(6)
	_showcase()
	await _frames(4)
	await _capture("preview_fx_day.png")
	fx.paused = false
	fx.clear()
	dn.force_hours(22.5)
	dn.set_lamp(cam.global_position + cam.global_basis.x * 1.6 + Vector3(0.0, 0.4, -0.5), true)
	amb._night_t = 0.0
	await _frames(4)
	fx.sparkle(amb._by_key["frog_0"].pos + Vector3(0.25, 0.3, 0.0), 8)
	for k in 12:
		fx.step(1.0 / 60.0)
	fx.paused = true
	await _frames(4)
	await _capture("preview_fx_night.png")
	get_tree().quit(0)


func _capture(name: String) -> void:
	post.set_shader_parameter("night", dn.night)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(ProjectSettings.globalize_path(OUT_DIR).path_join(name))
	print("capture : ", name)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _build_post() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post = ShaderMaterial.new()
	post.shader = load("res://src/render/shaders/paper_post.gdshader")
	var noise := FastNoiseLite.new()
	noise.frequency = 0.05
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.noise = noise
	post.set_shader_parameter("paper_tex", tex)
	rect.material = post
	layer.add_child(rect)
