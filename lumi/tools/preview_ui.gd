extends Node3D
## Aperçu de l'interface de dialogue : décor papier, petit personnage factice, bulle de parole
## et panneau de discussion avec quelques échanges. Capture dans tests/out/ puis quitte.
##
##   xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 \
##       --audio-driver Dummy res://scenes/preview_ui.tscn
##   Ajouter « -- --keep » pour garder la fenêtre ouverte et discuter (réponses de repli).

const OUT_DIR := "res://tests/out"


class FakeMind extends RefCounted:
	func get_snapshot() -> Dictionary:
		return {"emotions": {"curiosity": 0.8, "joy": 0.6, "attachment": 0.7},
			"needs": {"energy": 0.7, "satiety": 0.3}, "intention": {"type": "observe", "target": "la grenouille"},
			"place": "pond", "recent_discoveries": ["une grenouille"], "known_names": ["pomme", "marguerite"]}


class FaceMouth extends RefCounted:
	var mat: ShaderMaterial
	var mood := {"valence": 0.5}

	func set_mouth_level(level: float) -> void:
		mat.set_shader_parameter("mouth_open", level * 0.9)


var keep := false


func _ready() -> void:
	keep = "--keep" in OS.get_cmdline_user_args()
	_build_world()
	var lumi := _build_lumi()
	var cam := Camera3D.new()
	cam.fov = 42.0
	add_child(cam)
	cam.position = Vector3(-0.35, 1.05, 2.5)
	cam.look_at(Vector3(0.25, 0.42, 0.0))
	cam.current = true
	_build_paper_overlay()

	var ui := CanvasLayer.new()
	ui.layer = 2
	add_child(ui)
	var dialogue := Dialogue.new()
	dialogue.auto_start = false
	add_child(dialogue)
	dialogue.start_llm({"backend": "none"})
	dialogue.setup(FakeMind.new())
	var chat := ChatPanel.new()
	ui.add_child(chat)
	chat.bind(dialogue)
	var bubble := SpeechBubble.new()
	ui.add_child(bubble)
	bubble.setup(lumi, cam)
	bubble.head_offset = Vector3(0.0, 0.86, 0.0)
	var babble := Babble.new()
	var mouth := FaceMouth.new()
	mouth.mat = lumi.get_meta("face_mat")
	babble.mouth_target = mouth
	add_child(babble)
	set_meta("mouth", mouth)

	await get_tree().create_timer(0.3).timeout
	var ev := get_node("/root/Events")
	for pair in [["owner", "Coucou Lumi !"], ["lumi", "Coucou ! Je suis content de te voir."],
			["owner", "Tu fais quoi ?"], ["lumi", "J'observe une grenouille près de l'étang."],
			["owner", "C'est une grenouille verte."]]:
		ev.emit_signal("owner_message" if pair[0] == "owner" else "lumi_said", pair[1])
	ev.emit_signal("speech_started", "Oh ! Une grenouille verte… elle saute dans l'eau !", 2.4)
	await get_tree().create_timer(2.25).timeout
	await _capture("preview_ui.png")
	if keep:
		return
	# Seconde vue : bulle « … » (réflexion) et panneau estompé par l'inactivité.
	chat.idle_delay = 0.1
	ev.emit_signal("thinking_changed", true)
	chat._on_thinking(false)
	await get_tree().create_timer(2.6).timeout
	await _capture("preview_ui_thinking.png")
	get_tree().quit()


func _capture(file: String) -> void:
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	var img := get_viewport().get_texture().get_image()
	var path := ProjectSettings.globalize_path(OUT_DIR.path_join(file))
	img.save_png(path)
	print("capture : ", path)


func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Palette.PAPER
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var k := MeshKit.new()
	k.add_blob(MeshKit.xf(Vector3(0, -0.12, 0)), Vector3(7.0, 0.14, 7.0), 3, Palette.GRASS_DEEP, Palette.GRASS_LIGHT, 0.08, 1.2, 3)
	_add_mesh(k, Mats.toon(0.0, 0.0, 0.2))
	var deco := MeshKit.new()
	deco.add_blob(MeshKit.xf(Vector3(-1.1, 0.06, -0.9)), Vector3(0.3, 0.18, 0.24), 2, Palette.ROCK_SHADE, Palette.ROCK, 0.12, 2.0, 5)
	deco.add_blob(MeshKit.xf(Vector3(1.4, 0.04, -1.6)), Vector3(0.22, 0.12, 0.2), 2, Palette.ROCK_SHADE, Palette.ROCK, 0.15, 2.0, 9)
	for f in [[Vector3(-0.6, 0, 0.5), Palette.PINK], [Vector3(1.15, 0, 0.25), Palette.BUTTER], [Vector3(-1.5, 0, -0.2), Palette.LAVENDER], [Vector3(0.9, 0, -0.7), Palette.WHITE_PETAL]]:
		var p: Vector3 = f[0]
		deco.add_tube(Transform3D.IDENTITY, MeshKit.bezier(p, p + Vector3(0.02, 0.12, 0), p + Vector3(0.03, 0.24, 0.01), 4), MeshKit.radii_taper(5, 0.012, 0.008), 5, Palette.LEAF_DARK, Palette.LEAF)
		deco.add_blob(MeshKit.xf(p + Vector3(0.03, 0.26, 0.01)), Vector3(0.06, 0.03, 0.06), 1, f[1], f[1])
		deco.add_blob(MeshKit.xf(p + Vector3(0.03, 0.28, 0.01)), Vector3(0.022, 0.018, 0.022), 1, Palette.SUN_YELLOW, Palette.SUN_YELLOW)
	_add_mesh(deco, Mats.toon(0.8))


func _build_lumi() -> Node3D:
	var lumi := Node3D.new()
	lumi.position = Vector3(0.3, 0.0, 0.0)
	lumi.rotation.y = deg_to_rad(165.0)
	add_child(lumi)
	var body := MeshKit.new()
	body.add_blob(MeshKit.xf(Vector3(0, 0.2, 0)), Vector3(0.17, 0.2, 0.15), 3, Palette.LUMI_SKIN, Palette.LUMI_SKIN)
	body.add_blob(MeshKit.xf(Vector3(0, 0.36, 0)), Vector3(0.17, 0.05, 0.16), 3, Palette.LUMI_SCARF, Palette.CORAL)
	body.add_blob(MeshKit.xf(Vector3(-0.08, 0.03, 0)), Vector3(0.06, 0.04, 0.08), 2, Palette.LUMI_SKIN, Palette.LUMI_SKIN)
	body.add_blob(MeshKit.xf(Vector3(0.08, 0.03, 0)), Vector3(0.06, 0.04, 0.08), 2, Palette.LUMI_SKIN, Palette.LUMI_SKIN)
	body.add_tube(Transform3D.IDENTITY, MeshKit.bezier(Vector3(0, 0.68, 0), Vector3(0.0, 0.76, 0.02), Vector3(0.05, 0.82, 0.03), 5), MeshKit.radii_taper(6, 0.014, 0.01), 5, Palette.LUMI_SPROUT, Palette.LEAF_LIGHT)
	body.add_blob(MeshKit.xf(Vector3(0.09, 0.83, 0.03), Vector3(0, 0, -25)), Vector3(0.05, 0.018, 0.03), 2, Palette.LUMI_SPROUT, Palette.LEAF_LIGHT)
	body.add_blob(MeshKit.xf(Vector3(0.05, 0.84, 0.03)), Vector3(0.026, 0.026, 0.026), 2, Palette.LUMI_BUD, Palette.LUMI_BUD)
	var mi := MeshInstance3D.new()
	mi.mesh = body.commit()
	mi.material_override = Mats.toon(1.0)
	lumi.add_child(mi)
	var radii := Vector3(0.21, 0.19, 0.2)
	var head := MeshKit.new()
	head.add_blob(Transform3D.IDENTITY, radii, 3, Palette.LUMI_SKIN, Palette.LUMI_SKIN)
	var hm := MeshInstance3D.new()
	hm.mesh = head.commit()
	var face := Mats.face(radii)
	face.set_shader_parameter("mouth_curve", 0.5)
	face.set_shader_parameter("eye_smile", 0.15)
	hm.material_override = face
	hm.position = Vector3(0, 0.55, 0)
	lumi.add_child(hm)
	lumi.set_meta("face_mat", face)
	var shadow := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.6, 0.5)
	shadow.mesh = quad
	shadow.rotation.x = -PI / 2.0
	shadow.position = Vector3(0, 0.012, 0)
	shadow.material_override = Mats.blob_shadow(0.3)
	lumi.add_child(shadow)
	return lumi


func _add_mesh(k: MeshKit, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = k.commit()
	mi.material_override = mat
	add_child(mi)


func _build_paper_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 0
	add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://src/render/shaders/paper_post.gdshader")
	var noise := FastNoiseLite.new()
	noise.frequency = 0.04
	var tex := NoiseTexture2D.new()
	tex.width = 512
	tex.height = 512
	tex.seamless = true
	tex.noise = noise
	mat.set_shader_parameter("paper_tex", tex)
	rect.material = mat
	layer.add_child(rect)
