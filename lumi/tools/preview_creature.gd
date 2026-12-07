extends Node3D
## Aperçu de Lumi : le place dans un faux monde (vrai terrain) sur une prairie plate, le met
## dans différentes poses et émotions, le photographie en gros plan avec le post-traitement
## papier et enregistre tests/out/creature_<vue>.png, plus une planche contact
## (tests/out/creature_planche.png) qui réunit toutes les vues.
##
## xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 \
##     --audio-driver Dummy --fixed-fps 30 res://scenes/preview_creature.tscn [-- repos,nuit]

const OUT_DIR := "res://tests/out"
const SPOT := Vector2(-3.0, -14.0)
const THUMB := Vector2i(480, 270)
const COLS := 4
const SHOTS := ["repos", "profil", "dos", "marche", "course", "assis", "allonge", "endormi",
	"joie", "tristesse", "surprise", "curiosite", "perche", "porte", "saut", "nuit", "silhouette"]
const NIGHT_GLOBALS := {
	"lumi_night": 1.0,
	"lumi_light_level": 0.5,
	"lumi_sun_color": Color(0.42, 0.48, 0.72),
	"lumi_sky_color": Color(0.24, 0.28, 0.46),
	"lumi_ground_color": Color(0.14, 0.15, 0.24),
	"lumi_fog_color": Color(0.16, 0.19, 0.32),
}

var W = null
var C = null
var cam: Camera3D
var env: Environment
var paper: NoiseTexture2D
var _heading := 0.0
var _home := Vector3.ZERO
var _mood0 := {}
var _follow := false
var _cam := {"az": 0.0, "pitch": 0.2, "dist": 1.3, "aim": 0.27, "h": 0.0, "pos": Vector3.ZERO}
var _extra: Array[Node] = []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	W = load("res://tests/lib/stub_world.gd").new()
	add_child(W)
	W.build()
	C = load("res://src/creature/creature.gd").new()
	W.add_child(C)
	C.setup(W)
	_mood0 = C.mood.duplicate()
	# Lumi regarde vers le soleil (lumi_sun_dir) : visage éclairé de trois quarts.
	var sun: Vector3 = ProjectSettings.get_setting("shader_globals/lumi_sun_dir")["value"]
	_heading = atan2(-sun.x, -sun.z)
	_home = Vector3(SPOT.x, W.terrain.height_at(SPOT.x, SPOT.y) + 0.02, SPOT.y)
	C.teleport(_home, _heading)
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Palette.SKY_BLUE
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	cam = Camera3D.new()
	cam.fov = 40.0
	cam.near = 0.03
	cam.far = 120.0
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


func _process(_dt: float) -> void:
	if _follow and C != null:
		_place_cam()


func _run() -> void:
	if paper.get_image() == null:
		await paper.changed
	print("[aperçu] début (%d ms)" % Time.get_ticks_msec())
	var wanted: Array = SHOTS
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		wanted = Array(args[0].split(","))
	for shot in wanted:
		if not (shot in SHOTS):
			continue
		await _reset()
		await _stage(shot)
		await _frames(2)
		var img := get_viewport().get_texture().get_image()
		var path := "%s/creature_%s.png" % [OUT_DIR, shot]
		img.save_png(ProjectSettings.globalize_path(path))
		print("[aperçu] %s -> %s (%d ms, %d i/s)" % [shot, path, Time.get_ticks_msec(), Engine.get_frames_per_second()])
	_save_sheet()
	get_tree().quit()


## Remet Lumi debout au point de départ, humeur neutre, de jour, sans accessoire.
func _reset() -> void:
	_follow = false
	_set_night(false)
	if C.held != null:
		C.release_held()
	for n in _extra:
		if is_instance_valid(n):
			n.queue_free()
	_extra.clear()
	for k in W.entities.keys():
		W.entities.erase(k)
	C.mood = _mood0.duplicate()
	C.stand_up()
	C.teleport(_home, _heading)
	await _wait(1.2)


func _stage(shot: String) -> void:
	var fwd := Vector3(-sin(_heading), 0.0, -cos(_heading))
	match shot:
		"repos":
			_frame(28.0, 10.0, 1.25)
			C.look_at_point(cam.global_position, 3.0)
			await _wait(1.5)
		"profil":
			_frame(90.0, 6.0, 1.3)
			await _wait(1.0)
		"dos":
			_frame(150.0, 14.0, 1.3)
			await _wait(1.0)
		"marche", "course":
			var run := shot == "course"
			C.go_to(_home + fwd * 9.0, "run" if run else "walk", 0.2)
			_frame(70.0, 8.0, 1.6 if run else 1.4)
			_follow = true
			await _wait(1.35 if run else 1.6)
		"assis":
			C.sit_down()
			_frame(30.0, 14.0, 1.2)
			await _wait(1.6)
		"allonge":
			C.lie_down()
			_frame(55.0, 24.0, 1.3, 0.12)
			await _wait(2.0)
		"endormi":
			C.sleep()
			C.mood["fatigue"] = 1.0
			# Couché sur le flanc gauche, le visage tourné vers sa droite.
			_frame(-40.0, 22.0, 1.15, 0.1)
			await _wait(3.0)
		"joie":
			C.mood.merge({"valence": 0.9, "arousal": 0.7, "joy": 1.0, "excitement": 0.5}, true)
			_frame(25.0, 10.0, 1.2)
			await _wait(1.0)
			C.play_gesture("happy_bounce")
			await _wait(0.42)
		"tristesse":
			C.mood.merge({"valence": -0.8, "arousal": 0.2, "joy": 0.0, "sadness": 1.0, "curiosity": 0.0}, true)
			_frame(25.0, 12.0, 1.2)
			await _wait(2.2)
		"surprise":
			_frame(25.0, 10.0, 1.2)
			await _wait(0.2)
			C.mood.merge({"arousal": 0.9, "surprise": 1.0}, true)
			await _wait(0.32)
		"curiosite":
			var side := Vector3(fwd.z, 0.0, -fwd.x)
			var p := _home + fwd * 0.45 + side * 0.3
			_add("pebble", p)
			C.mood.merge({"curiosity": 1.0, "arousal": 0.55, "valence": 0.3}, true)
			C.look_at_point(p + Vector3(0, 0.04, 0), 4.0)
			_frame(30.0, 12.0, 1.25)
			await _wait(1.6)
		"perche":
			var e = _add("stump", _home + fwd * 0.62, 0)
			_frame(45.0, 12.0, 1.6, 0.45)
			await _wait(0.3)
			await C.perform("sit_on", e)
			await _wait(1.2)
			_frame(30.0, 12.0, 1.5, 0.5, C.rotation.y)
		"porte":
			var b = _add("ball", _home + fwd * 0.35 + Vector3(0, 0.15, 0))
			await _wait(0.2)
			C.hold(b)
			C.mood.merge({"joy": 0.6, "valence": 0.6}, true)
			_frame(30.0, 10.0, 1.25)
			await _wait(1.4)
		"saut":
			var pj: Dictionary = C.get_script().predict_jump(0.35, 0.75)
			_frame(80.0, 6.0, 2.1, 0.5 * float(pj["apex"]) + 0.25)
			_cam["pos"] = _cam["pos"] + fwd * float(pj["apex_dist"])
			_place_cam()
			C.jump(fwd, 0.35, 0.75)
			await _wait(float(pj["crouch"]) + float(pj["apex_time"]) * 0.8)
		"nuit":
			_set_night(true)
			C.mood.merge({"calm": 0.8, "fatigue": 0.4}, true)
			_frame(28.0, 10.0, 1.25)
			await _wait(1.5)
		"silhouette":
			_frame(35.0, 12.0, 6.0)
			await _wait(1.0)


## Cadre la caméra autour de Lumi : azimut relatif à son regard (0 = de face, > 0 = sa gauche),
## inclinaison, distance, hauteur du point visé au-dessus de ses pieds.
func _frame(az_deg: float, pitch_deg: float, dist: float, aim := 0.27, heading := NAN) -> void:
	_cam = {"az": deg_to_rad(az_deg), "pitch": deg_to_rad(pitch_deg), "dist": dist, "aim": aim,
		"h": _heading if is_nan(heading) else heading, "pos": C.global_position}
	_place_cam()


func _place_cam() -> void:
	var base: Vector3 = C.global_position if _follow else _cam["pos"]
	var focus := base + Vector3(0, float(_cam["aim"]), 0)
	var dir := Basis(Vector3.UP, float(_cam["h"]) + float(_cam["az"])) * Vector3(0, 0, -1)
	var pitch: float = _cam["pitch"]
	var pos := focus + dir * cos(pitch) * float(_cam["dist"]) + Vector3.UP * sin(pitch) * float(_cam["dist"])
	cam.look_at_from_position(pos, focus)


func _add(kind: String, pos: Vector3, variant := 0):
	var p := Vector3(pos.x, maxf(pos.y, W.terrain.height_at(pos.x, pos.z)), pos.z)
	var e = W.add_entity(kind, p, "", variant)
	_extra.append(e.node)
	return e


func _set_night(on: bool) -> void:
	for k in NIGHT_GLOBALS:
		var v = NIGHT_GLOBALS[k] if on else ProjectSettings.get_setting("shader_globals/" + k)["value"]
		RenderingServer.global_shader_parameter_set(k, v)
	env.background_color = Color(0.13, 0.16, 0.3) if on else Palette.SKY_BLUE


func _wait(t: float) -> void:
	await get_tree().create_timer(t, false).timeout


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Planche contact : toutes les vues présentes dans tests/out (même celles d'un passage
## précédent), réduites, dans l'ordre de SHOTS, COLS par ligne.
func _save_sheet() -> void:
	var imgs: Array[Image] = []
	for shot in SHOTS:
		var img := Image.load_from_file(ProjectSettings.globalize_path("%s/creature_%s.png" % [OUT_DIR, shot]))
		if img != null and not img.is_empty():
			imgs.append(img)
	if imgs.is_empty():
		return
	var rows := int(ceil(float(imgs.size()) / COLS))
	var sheet := Image.create(COLS * THUMB.x, rows * THUMB.y, false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.2, 0.2, 0.2))
	for i in imgs.size():
		var th: Image = imgs[i].duplicate()
		th.convert(Image.FORMAT_RGB8)
		th.resize(THUMB.x, THUMB.y, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(th, Rect2i(Vector2i.ZERO, THUMB), Vector2i((i % COLS) * THUMB.x, (i / COLS) * THUMB.y))
	var path := "%s/creature_planche.png" % OUT_DIR
	sheet.save_png(ProjectSettings.globalize_path(path))
	print("[aperçu] planche -> %s" % path)
