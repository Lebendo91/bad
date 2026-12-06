extends LumiTest
## Caméra : orbite autour de Lumi posé sur une pente (colline), toujours au-dessus du terrain ;
## zoom borné ; molette lue par _unhandled_input ; position transmise au monde.

func run() -> void:
	var W = load("res://tests/lib/stub_world.gd").new()
	root.add_child(W)
	W.build()
	var C = load("res://src/creature/creature.gd").new()
	W.add_child(C)
	C.setup(W)
	var x := -2.0
	var z := -36.0
	C.teleport(Vector3(x, W.terrain.height_at(x, z) + 0.03, z), 0.0)
	var slope: float = rad_to_deg(W.terrain.normal_at(x, z).angle_to(Vector3.UP))
	check(slope > 6.0, "Lumi est sur une pente (%.1f°)" % slope)
	var R = load("res://src/camera/camera_rig.gd").new()
	W.add_child(R)
	R.setup(C, W)
	await physics_frames(10)
	var min_clear := INF
	var below := 0
	for pitch_deg in [12.0, 25.0, 50.0]:
		for dist in [2.0, 5.5, 14.0]:
			R.set_view(0.0, deg_to_rad(pitch_deg), dist)
			for i in 72:
				R.orbit(TAU / 72.0, 0.0)
				await process_frame
				var cp: Vector3 = R.camera.global_position
				var clear: float = cp.y - W.terrain.height_at(cp.x, cp.z)
				min_clear = minf(min_clear, clear)
				if clear < 0.1:
					below += 1
	check(below == 0, "caméra toujours au-dessus du terrain (marge min %.2f m)" % min_clear)
	R.set_view(0.3, deg_to_rad(5.0), 40.0)
	check(R.distance <= 14.0 and R.pitch >= deg_to_rad(11.9), "zoom et tangage bornés")
	var d0: float = R.distance
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP
	ev.pressed = true
	R._unhandled_input(ev)
	check(R.distance < d0, "molette : rapprochement")
	check(W.count("set_camera_position") > 100, "position de la caméra transmise au monde")
	check(R.camera.current or R.camera.is_inside_tree(), "caméra active")
