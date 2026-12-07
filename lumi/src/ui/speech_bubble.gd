class_name SpeechBubble
extends Control
## Bulle de parole au-dessus de la tête de Lumi.
##
## Position : Camera3D.unproject_position(cible + head_offset), lissée, gardée dans l'écran,
## masquée si la cible est derrière la caméra ou hors champ. Apparition douce, texte dévoilé
## au rythme de la parole, disparition après 2,5 s + 0,06 s par caractère. Pendant la
## réflexion du modèle : trois petits points. Suit Events.speech_started / thinking_changed.

var target: Node3D = null
var camera: Camera3D = null         ## null : caméra active de la vue
var head_offset := Vector3(0.0, 0.8, 0.0)
var listen_events := true
var base_life := 2.5
var life_per_char := 0.06
var max_text_width := 230.0
var screen_margin := 10.0
var font_size := 17

const PAD := Vector2(13, 9)
const TAIL := 11.0
const DOTS_SIZE := Vector2(58, 30)

var _card: PaperCard
var _label: Label
var _dots: Control
var _text := ""
var _speech_t := 0.0
var _speech_dur := 1.0
var _life := 0.0
var _speaking := false
var _thinking := false
var _mode := ""                     ## "", "text" ou "dots"
var _alpha := 0.0
var _pop := 0.0
var _anchor := Vector2.ZERO
var _anchor_ready := false
var _on_screen := false
var _body := Vector2.ZERO


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card = PaperCard.new()
	_card.pointer = true
	_card.fill = Color(LumiTheme.PAPER_LIGHT, 0.96)
	_card.ink = Color(LumiTheme.INK, 0.82)
	_card.border = 1.6
	_card.radius = 15.0
	_card.visible = false
	add_child(_card)
	_label = Label.new()
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.add_theme_font_override("font", LumiTheme.font())
	_label.add_theme_font_size_override("font_size", font_size)
	_label.add_theme_color_override("font_color", LumiTheme.INK_DARK)
	_label.position = PAD
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(_label)
	_dots = Control.new()
	_dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dots.draw.connect(_draw_dots)
	_card.add_child(_dots)
	if listen_events:
		DialogueUtil.connect_event("speech_started", _on_speech_started)
		DialogueUtil.connect_event("thinking_changed", set_thinking)


func _exit_tree() -> void:
	DialogueUtil.disconnect_event("speech_started", _on_speech_started)
	DialogueUtil.disconnect_event("thinking_changed", set_thinking)


func setup(p_target: Node3D, p_camera: Camera3D = null) -> void:
	target = p_target
	camera = p_camera


## Affiche une réplique (appelé par Events.speech_started ou directement).
func show_text(text: String, duration := 1.0) -> void:
	_text = DialogueUtil.clean_line(text, 400)
	if _text == "":
		return
	_speech_t = 0.0
	_speech_dur = maxf(duration, 0.2)
	_life = maxf(base_life + life_per_char * _text.length(), _speech_dur + 1.0)
	_speaking = true
	_set_mode("text")


func set_thinking(active: bool) -> void:
	_thinking = active


func is_showing() -> bool:
	return _card.visible and _alpha > 0.05


func current_text() -> String:
	return _text if _mode == "text" else ""


func is_thinking_visible() -> bool:
	return _mode == "dots" and is_showing()


func bubble_rect() -> Rect2:
	return Rect2(_card.position, _body)


func _on_speech_started(text: String, duration: float) -> void:
	show_text(text, duration)


func _set_mode(m: String) -> void:
	if m == _mode and m != "text":
		return
	var was_hidden := _mode == "" or _alpha < 0.05
	_mode = m
	if m == "text":
		var f := LumiTheme.font()
		var w := minf(f.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 2.0, max_text_width)
		var sz := f.get_multiline_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, w, font_size)
		_label.text = _text
		_label.size = Vector2(w, sz.y)
		_label.custom_minimum_size = Vector2(w, 0)
		_label.visible_ratio = 0.0
		_label.visible = true
		_dots.visible = false
		_body = Vector2(w, sz.y) + PAD * 2.0
	elif m == "dots":
		_label.visible = false
		_dots.visible = true
		_body = DOTS_SIZE
		_dots.size = DOTS_SIZE
	if was_hidden and m != "":
		_pop = 0.0


func _process(delta: float) -> void:
	if _speaking:
		_speech_t += delta
		_label.visible_ratio = clampf(_speech_t / maxf(_speech_dur * 0.9, 0.15), 0.0, 1.0)
		if _speech_t >= _life:
			_speaking = false
	var want := ""
	if _speaking and not (_thinking and _speech_t > _speech_dur + 0.6):
		want = "text"
	elif _thinking:
		want = "dots"
	if want != "" and want != _mode:
		_set_mode(want)
	_update_anchor(delta)
	var visible_wanted := want != "" and _on_screen
	var rate := 12.0 if visible_wanted else 7.0
	_alpha = lerpf(_alpha, 1.0 if visible_wanted else 0.0, 1.0 - exp(-rate * delta))
	_pop = lerpf(_pop, 1.0, 1.0 - exp(-10.0 * delta))
	if _alpha < 0.01 and not visible_wanted:
		_alpha = 0.0
		if want == "":
			_mode = ""
	_card.visible = _alpha > 0.0
	if not _card.visible:
		return
	_card.modulate.a = _alpha
	_layout()
	if _mode == "dots":
		_dots.queue_redraw()


func _update_anchor(delta: float) -> void:
	var cam := camera if camera != null and is_instance_valid(camera) else get_viewport().get_camera_3d()
	if target == null or not is_instance_valid(target) or cam == null or not target.is_inside_tree():
		_on_screen = false
		return
	var p := target.global_position + head_offset
	if cam.is_position_behind(p):
		_on_screen = false
		return
	var sp := cam.unproject_position(p)
	var vp := get_viewport_rect()
	_on_screen = vp.grow(-4.0).has_point(sp)
	if not _anchor_ready:
		_anchor = sp
		_anchor_ready = true
	else:
		_anchor = _anchor.lerp(sp, 1.0 - exp(-18.0 * delta))


func _layout() -> void:
	var vp := get_viewport_rect().size
	var pos := _anchor - Vector2(_body.x * 0.5, _body.y + TAIL)
	pos.x = clampf(pos.x, screen_margin, maxf(screen_margin, vp.x - _body.x - screen_margin))
	pos.y = clampf(pos.y, screen_margin, maxf(screen_margin, vp.y - _body.y - TAIL - screen_margin))
	_card.position = pos.round()
	_card.size = _body
	var tip := _anchor - _card.position
	tip.x = clampf(tip.x, 8.0, _body.x - 8.0)
	tip.y = maxf(tip.y, _body.y + 6.0)
	_card.pointer_tip = tip
	_card.pivot_offset = Vector2(tip.x, _body.y)
	_card.scale = Vector2.ONE * (0.88 + 0.12 * _pop)
	_card.queue_redraw()


func _draw_dots() -> void:
	var t := float(Time.get_ticks_msec()) / 1000.0
	var c := Color(LumiTheme.INK, 0.75)
	for i in 3:
		var bounce := maxf(0.0, sin(t * 6.0 - i * 0.9)) * 3.5
		_dots.draw_circle(Vector2(DOTS_SIZE.x * 0.5 + (i - 1) * 11.0, DOTS_SIZE.y * 0.5 - bounce + 1.0), 3.2, c, true, -1.0, true)
