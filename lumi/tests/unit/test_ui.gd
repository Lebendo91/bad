extends LumiTest
## Interface : instanciation du panneau de discussion et de la bulle, envoi par Entrée, Échap,
## affichage des échanges, estompage, bulle positionnée au-dessus de la cible et masquée hors champ.


class FakeDialogue extends RefCounted:
	var sent: Array[String] = []

	func send(t: String) -> void:
		sent.append(t)

	func get_history(_n := 30) -> Array:
		return [{"role": "owner", "text": "Coucou"}, {"role": "lumi", "text": "Bonjour !"}]


func run() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.gui_disable_input = false
	root.add_child(vp)
	var ev: Node = root.get_node("Events")

	# --- Panneau de discussion ---
	var chat := ChatPanel.new()
	vp.add_child(chat)
	await frames(2)
	var r := chat.get_rect()
	check(r.size.is_equal_approx(ChatPanel.PANEL_SIZE), "panneau ≈ 360×200 (%s)" % r.size)
	check(r.position.x < 40.0 and absf(r.end.y - (720.0 - ChatPanel.SCREEN_MARGIN.y)) < 1.0, "coin inférieur gauche (%s)" % r)
	var fd := FakeDialogue.new()
	chat.bind(fd)
	check(chat.message_count() == 2, "historique affiché au démarrage")
	var submitted: Array = []
	chat.submitted.connect(func(t: String) -> void: submitted.append(t))
	chat.focus_input()
	await frames(1)
	check(chat.has_input_focus(), "champ « Écris à Lumi… » activé")
	chat.set_input_text("  Bonjour Lumi  ")
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.physical_keycode = KEY_ENTER
	enter.pressed = true
	vp.push_input(enter)
	await frames(1)
	check(submitted == ["Bonjour Lumi"] and fd.sent == ["Bonjour Lumi"], "Entrée : message envoyé au dialogue (%s)" % [submitted])
	check(chat.input_text() == "", "champ vidé après l'envoi")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	vp.push_input(esc)
	await frames(1)
	check(not chat.has_input_focus(), "Échap : le champ perd le focus")
	vp.push_input(enter)
	await frames(1)
	check(chat.has_input_focus(), "Entrée hors du champ : le champ s'ouvre")
	chat.focus_input()
	vp.push_input(esc)
	await frames(1)

	ev.emit_signal("owner_message", "Tu fais quoi ?")
	ev.emit_signal("lumi_said", "J'observe une grenouille près de l'étang.")
	await frames(2)
	check(chat.message_count() == 4, "échanges ajoutés depuis Events (%d)" % chat.message_count())
	ev.emit_signal("thinking_changed", true)
	await frames(1)
	check(chat.is_thinking_visible(), "indicateur de réflexion visible")
	ev.emit_signal("thinking_changed", false)
	chat.idle_delay = 0.2
	await frames(150)
	check(chat.modulate.a < 0.6, "le panneau s'estompe quand il est inactif (%.2f)" % chat.modulate.a)
	chat.idle_delay = 9.0
	ev.emit_signal("lumi_said", "Coucou !")
	await frames(30)
	check(chat.modulate.a > 0.8, "il revient quand un message arrive (%.2f)" % chat.modulate.a)

	# --- Bulle de parole ---
	var cam := Camera3D.new()
	vp.add_child(cam)
	cam.position = Vector3(0, 1.2, 3.0)
	cam.look_at(Vector3(0, 0.4, 0))
	cam.current = true
	var head := Node3D.new()
	vp.add_child(head)
	var bubble := SpeechBubble.new()
	vp.add_child(bubble)
	bubble.setup(head, cam)
	await frames(2)
	check(not bubble.is_showing(), "bulle cachée au repos")
	ev.emit_signal("speech_started", "Bonjour Paul ! Je suis content de te voir.", 1.0)
	await frames(30)
	check(bubble.is_showing() and bubble.current_text().begins_with("Bonjour Paul"), "bulle affichée avec le texte")
	var anchor := cam.unproject_position(head.global_position + bubble.head_offset)
	var br := bubble.bubble_rect()
	check(Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(br), "bulle dans l'écran (%s)" % br)
	check(br.end.y <= anchor.y and absf(br.get_center().x - anchor.x) < br.size.x, "bulle au-dessus de la tête (%s, ancre %s)" % [br, anchor])
	var life := bubble.base_life + bubble.life_per_char * "Bonjour Paul ! Je suis content de te voir.".length()
	await frames(int(life * 60.0) + 40)
	check(not bubble.is_showing(), "bulle disparue après %.1f s" % life)
	ev.emit_signal("thinking_changed", true)
	await frames(20)
	check(bubble.is_thinking_visible(), "« … » pendant la réflexion")
	ev.emit_signal("thinking_changed", false)
	ev.emit_signal("speech_started", "Me voilà !", 0.6)
	await frames(10)
	head.position = Vector3(0, 0, 6.0)   # derrière la caméra
	await frames(40)
	check(not bubble.is_showing(), "bulle masquée quand la cible est hors champ")
	head.position = Vector3(2.6, 0.0, 0.0)
	await frames(30)
	var br2 := bubble.bubble_rect()
	check(not bubble.is_showing() or Rect2(Vector2.ZERO, Vector2(1280, 720)).encloses(br2), "près du bord : bulle gardée dans l'écran")
	vp.queue_free()
