class_name ChatPanel
extends Control
## Petite fenêtre de discussion, discrète, dans le coin inférieur gauche.
##
## Carte « papier » semi-transparente, échanges récents + historique déroulant, champ
## « Écris à Lumi… ». Entrée : envoyer (ou ouvrir le champ s'il n'a pas le focus) ;
## Échap : quitter le champ. Le panneau s'estompe quand il est inactif.
## Affichage alimenté par Events (owner_message, lumi_said, thinking_changed, toast).

signal submitted(text: String)

const PANEL_SIZE := Vector2(360, 200)
const SCREEN_MARGIN := Vector2(18, 18)
const FONT_SIZE := 14
const MAX_CHIP_WIDTH := 262.0

var dialogue: Object = null           ## objet avec send(text) (Dialogue), facultatif
var idle_delay := 9.0
var idle_alpha := 0.38
var max_rows := 150
var listen_events := true

var _card: PaperCard
var _scroll: ScrollContainer
var _list: VBoxContainer
var _field: LineEdit
var _thinking_row: HBoxContainer
var _thinking_label: Label
var _idle := 0.0
var _alpha := 1.0
var _thinking := false
var _dots_t := 0.0
var _stick_bottom := true


func _ready() -> void:
	theme = LumiTheme.panel_theme(FONT_SIZE)
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	offset_left = SCREEN_MARGIN.x
	offset_right = SCREEN_MARGIN.x + PANEL_SIZE.x
	offset_top = -SCREEN_MARGIN.y - PANEL_SIZE.y
	offset_bottom = -SCREEN_MARGIN.y
	custom_minimum_size = PANEL_SIZE

	_card = PaperCard.new()
	_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_card)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 7)
	margin.add_child(col)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 5)
	_scroll.add_child(_list)
	var bar := _scroll.get_v_scroll_bar()
	bar.custom_minimum_size.x = 6
	bar.changed.connect(_on_scroll_changed)
	bar.value_changed.connect(_on_scroll_value)

	_thinking_row = HBoxContainer.new()
	_thinking_label = Label.new()
	_thinking_label.add_theme_color_override("font_color", Color(LumiTheme.INK, 0.6))
	_thinking_label.add_theme_font_size_override("font_size", FONT_SIZE - 1)
	_thinking_row.add_child(_thinking_label)
	_thinking_row.visible = false
	_list.add_child(_thinking_row)

	_field = LineEdit.new()
	_field.placeholder_text = "Écris à Lumi…"
	_field.max_length = 300
	_field.context_menu_enabled = false
	_field.caret_blink = true
	if "keep_editing_on_text_submit" in _field:
		_field.set("keep_editing_on_text_submit", true)
	_field.text_submitted.connect(_on_submit)
	_field.focus_entered.connect(_poke)
	_field.text_changed.connect(func(_t: String) -> void: _poke())
	col.add_child(_field)

	if listen_events:
		DialogueUtil.connect_event("owner_message", _on_owner_message)
		DialogueUtil.connect_event("lumi_said", _on_lumi_said)
		DialogueUtil.connect_event("thinking_changed", _on_thinking)
		DialogueUtil.connect_event("toast", _on_toast)


func _exit_tree() -> void:
	DialogueUtil.disconnect_event("owner_message", _on_owner_message)
	DialogueUtil.disconnect_event("lumi_said", _on_lumi_said)
	DialogueUtil.disconnect_event("thinking_changed", _on_thinking)
	DialogueUtil.disconnect_event("toast", _on_toast)


## Relie le panneau au dialogue et affiche l'historique déjà connu.
func bind(p_dialogue: Object) -> void:
	dialogue = p_dialogue
	if dialogue != null and dialogue.has_method("get_history"):
		for m in dialogue.call("get_history", 30):
			if m is Dictionary:
				add_message(str(m.get("role", "")), str(m.get("text", "")), false)


## role : "owner", "lumi" ou "note" (petite remarque discrète, centrée).
func add_message(role: String, text: String, animate := true) -> void:
	if _list == null or text.strip_edges() == "":
		return
	var row := HBoxContainer.new()
	var lab := Label.new()
	lab.text = text
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if role == "note":
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		lab.add_theme_color_override("font_color", Color(LumiTheme.INK, 0.55))
		lab.add_theme_font_size_override("font_size", FONT_SIZE - 2)
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lab.custom_minimum_size.x = MAX_CHIP_WIDTH
		row.add_child(lab)
	else:
		row.alignment = BoxContainer.ALIGNMENT_END if role == "owner" else BoxContainer.ALIGNMENT_BEGIN
		var chip := PanelContainer.new()
		var tint := LumiTheme.OWNER_TINT if role == "owner" else LumiTheme.LUMI_TINT
		chip.add_theme_stylebox_override("panel", LumiTheme.flat(Color(tint, 0.42), 9, 0, Color.TRANSPARENT, Vector4(8, 3, 8, 4)))
		var w := LumiTheme.font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x + 2.0
		lab.custom_minimum_size.x = minf(w, MAX_CHIP_WIDTH)
		chip.add_child(lab)
		row.add_child(chip)
	_list.add_child(row)
	_list.move_child(_thinking_row, _list.get_child_count() - 1)
	while _list.get_child_count() - 1 > max_rows:
		var old := _list.get_child(0)
		_list.remove_child(old)
		old.queue_free()
	if animate:
		row.modulate.a = 0.0
		create_tween().tween_property(row, "modulate:a", 1.0, 0.25)
	_stick_bottom = true
	_poke()


func message_count() -> int:
	return maxi(0, _list.get_child_count() - 1) if _list else 0


func focus_input() -> void:
	_field.grab_focus()
	if _field.has_method("edit"):
		_field.call("edit")
	_poke()


func has_input_focus() -> bool:
	return _field != null and _field.has_focus()


func input_text() -> String:
	return _field.text


func set_input_text(t: String) -> void:
	_field.text = t


## Envoie le texte du champ (comme la touche Entrée).
func submit() -> void:
	_on_submit(_field.text)


func is_thinking_visible() -> bool:
	return _thinking_row != null and _thinking_row.visible


func _on_submit(text: String) -> void:
	var t := text.strip_edges()
	if t.is_empty():
		_field.release_focus()
		return
	_field.clear()
	submitted.emit(t)
	if dialogue != null and is_instance_valid(dialogue) and dialogue.has_method("send"):
		dialogue.call("send", t)
	_poke()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _field != null and _field.has_focus():
			_field.release_focus()
			get_viewport().set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or _field == null or _field.has_focus():
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER):
		focus_input()
		get_viewport().set_input_as_handled()


func _on_owner_message(text: String) -> void:
	add_message("owner", text)


func _on_lumi_said(text: String) -> void:
	add_message("lumi", text)


func _on_toast(text: String) -> void:
	add_message("note", text)


func _on_thinking(active: bool) -> void:
	_thinking = active
	_thinking_row.visible = active
	_dots_t = 0.0
	_stick_bottom = true
	_poke()


func _on_scroll_changed() -> void:
	if _stick_bottom:
		var bar := _scroll.get_v_scroll_bar()
		_scroll.scroll_vertical = int(bar.max_value)


func _on_scroll_value(v: float) -> void:
	var bar := _scroll.get_v_scroll_bar()
	_stick_bottom = v >= bar.max_value - bar.page - 4.0


func _poke() -> void:
	_idle = 0.0


func _process(delta: float) -> void:
	_idle += delta
	var hovered := get_global_rect().has_point(get_global_mouse_position())
	var active := hovered or has_input_focus() or _thinking or _idle < idle_delay
	var target := 1.0 if active else idle_alpha
	_alpha = lerpf(_alpha, target, 1.0 - exp(-(8.0 if target > _alpha else 1.6) * delta))
	modulate.a = _alpha
	if _thinking:
		_dots_t += delta
		_thinking_label.text = "Lumi réfléchit" + ".".repeat(1 + int(_dots_t * 2.5) % 3)
