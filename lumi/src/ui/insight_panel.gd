class_name InsightPanel
extends Control
## Carnet d'étude (F1) : carte papier discrète, MASQUÉE par défaut, en haut à droite.
## Rafraîchi à 2 Hz (seulement quand il est visible) depuis mind.get_snapshot() : émotions et
## besoins (barres douces), intention en cours, meilleures options et leurs probabilités,
## curiosité et progrès, erreur du modèle d'effets, réussite du saut, noms appris, dernières
## lignes du journal. Lecture seule : il n'agit jamais sur l'esprit.

const PANEL_SIZE := Vector2(300, 640)
const SCREEN_MARGIN := Vector2(18, 18)
const REFRESH := 0.5
const JOURNAL_EVERY := 4            ## le journal (lecture en base) n'est relu qu'une fois sur 4
const FONT_SIZE := 13

var mind = null                     ## Mind (facultatif)
var store = null                    ## MemoryStore (facultatif)
var language = null                 ## Language du dialogue (facultatif)
var data := {}                      ## dernières valeurs affichées (lues par les tests)

var _emo_bars: BarList
var _need_bars: BarList
var _text: Label
var _journal: Label
var _acc := 0.0
var _n := 0
var _journal_cache: Array = []


## Barres douces : étiquette, piste claire, remplissage arrondi, valeur.
class BarList extends Control:
	const ROW := 16.0
	const LABEL_W := 92.0
	var rows: Array = []            ## [[étiquette, valeur 0..1, couleur]]
	var _track := LumiTheme.flat(Color(LumiTheme.INK, 0.08), 3, 0, Color.TRANSPARENT, Vector4.ZERO)
	var _fill := LumiTheme.flat(Color.WHITE, 3, 0, Color.TRANSPARENT, Vector4.ZERO)

	func set_rows(r: Array) -> void:
		rows = r
		custom_minimum_size.y = rows.size() * ROW
		queue_redraw()

	func _draw() -> void:
		var font := LumiTheme.font()
		var w := size.x - LABEL_W - 34.0
		for i in rows.size():
			var y := i * ROW
			var v := clampf(float(rows[i][1]), 0.0, 1.0)
			draw_string(font, Vector2(0, y + 12), str(rows[i][0]), HORIZONTAL_ALIGNMENT_LEFT, LABEL_W - 4, 12, Color(LumiTheme.INK_DARK, 0.85))
			draw_style_box(_track, Rect2(LABEL_W, y + 6, w, 6))
			if v > 0.01:
				_fill.bg_color = rows[i][2]
				draw_style_box(_fill, Rect2(LABEL_W, y + 6, maxf(w * v, 6.0), 6))
			draw_string(font, Vector2(LABEL_W + w + 6, y + 12), ("%.2f" % v).replace(".", ","), HORIZONTAL_ALIGNMENT_LEFT, 30, 11, Color(LumiTheme.INK, 0.7))


func _ready() -> void:
	visible = false
	theme = LumiTheme.panel_theme(FONT_SIZE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -SCREEN_MARGIN.x - PANEL_SIZE.x
	offset_right = -SCREEN_MARGIN.x
	offset_top = SCREEN_MARGIN.y
	offset_bottom = SCREEN_MARGIN.y + PANEL_SIZE.y
	var card := PaperCard.new()
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 13)
	add_child(margin)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 4)
	margin.add_child(col)
	col.add_child(_label("Carnet d'étude", 16, LumiTheme.INK_DARK))
	col.add_child(_label("Émotions", 12, Color(LumiTheme.INK, 0.6)))
	_emo_bars = BarList.new()
	col.add_child(_emo_bars)
	col.add_child(_label("Besoins", 12, Color(LumiTheme.INK, 0.6)))
	_need_bars = BarList.new()
	col.add_child(_need_bars)
	_text = _label("", 12, Color(LumiTheme.INK_DARK, 0.9))
	col.add_child(_text)
	_journal = _label("", 11, Color(LumiTheme.INK, 0.85))
	_journal.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_journal.clip_text = true
	col.add_child(_journal)


func setup(p_mind, p_store = null, p_language = null) -> void:
	mind = p_mind
	store = p_store
	language = p_language


func toggle() -> void:
	visible = not visible
	if visible:
		_n = 0
		refresh()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		toggle()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not visible:
		return
	_acc += delta
	if _acc >= REFRESH:
		_acc = 0.0
		refresh()


## Relit l'état de l'esprit (et le journal une fois sur JOURNAL_EVERY) puis met à jour l'affichage.
func refresh() -> void:
	var snap := {}
	if mind != null and is_instance_valid(mind) and mind.has_method("get_snapshot"):
		var s: Variant = mind.get_snapshot()
		if s is Dictionary:
			snap = s
	data = collect(snap)
	if _n % JOURNAL_EVERY == 0:
		_journal_cache = _journal_lines(5)
	data["journal"] = _journal_cache
	_n += 1
	_render()


## Données affichées, tirées de l'instantané (et, à défaut, des modules de l'esprit en lecture).
func collect(snap: Dictionary) -> Dictionary:
	var d := {"emotions": [], "needs": [], "intention": "", "options": [], "curiosity": 0.0, "progress": -1.0,
		"model_error": -1.0, "jump_success": -1.0, "jump_trials": 0, "names": [], "known_fraction": -1.0,
		"language_level": -1, "words_known": 0, "words_learned": 0}
	var emo: Dictionary = snap.get("emotions", {}) if snap.get("emotions") is Dictionary else {}
	for k in Emotions.NAMES:
		if emo.has(k):
			d["emotions"].append([Emotions.NAMES_FR.get(k, k), float(emo[k]), Color(LumiTheme.OWNER_TINT, 0.95)])
	var nd: Dictionary = snap.get("needs", {}) if snap.get("needs") is Dictionary else {}
	for k in Needs.NAMES:
		if nd.has(k):
			d["needs"].append([Needs.NAMES_FR.get(k, k), float(nd[k]), Color(LumiTheme.LUMI_TINT.darkened(0.08), 0.95)])
	d["curiosity"] = float(emo.get("curiosity", 0.0))
	var act: Variant = snap.get("activity", "")
	if act is Dictionary:
		d["intention"] = str(act.get("label_fr", act.get("type", "")))
		if str(act.get("reason", "")) != "":
			d["intention"] += " — " + str(act["reason"])
	elif bool(snap.get("sleeping", false)):
		d["intention"] = "dort"
	elif str(act) != "":
		d["intention"] = "rien de précis" if str(act) == "idle" else str(act)
	d["options"] = _options(snap)
	d["jump_success"] = float(snap.get("jump_success", -1.0))
	d["known_fraction"] = float(snap.get("known_fraction", -1.0))
	var names: Variant = snap.get("known_names", [])
	if names is Array:
		d["names"] = names.duplicate()
	if language != null and language.has_method("level"):
		d["language_level"] = int(language.level())
		d["words_known"] = int(language.known_count())
		d["words_learned"] = int(language.learned_count())
	if mind != null and is_instance_valid(mind):
		var fx: Variant = mind.get("effects")
		if fx is Object and fx.has_method("stats"):
			d["model_error"] = float((fx.stats() as Dictionary).get("error", -1.0))
		var pr: Variant = mind.get("progress")
		if pr is Object and pr.has_method("top"):
			var top: Array = pr.top(1)
			if not top.is_empty():
				d["progress"] = float(top[0][1])
		var js: Variant = mind.get("jump_skill")
		if js is Object and js.has_method("trial_count"):
			d["jump_trials"] = int(js.trial_count())
	return d


## Meilleures options [[nom, probabilité]] : instantané (« options »), sinon dernier choix connu.
func _options(snap: Dictionary) -> Array:
	var src: Variant = snap.get("options", snap.get("top_options"))
	var dec: Variant = mind.get("decision") if mind != null and is_instance_valid(mind) else null
	var last: Variant = dec.get("last") if dec is Object else null
	if not (src is Array) and last is Dictionary and last.get("top") is Array:
		src = last["top"]
	var out := []
	if src is Array:
		for o in src:
			if o is Dictionary:
				out.append([str(o.get("label_fr", o.get("label", o.get("type", "?")))), float(o.get("p", o.get("prob", 0.0)))])
			elif o is Array and o.size() >= 2:
				out.append([str(o[0]), float(o[1])])
		out.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
		return out.slice(0, 3)
	if last is Dictionary and last.has("p"):
		out.append([str(last.get("label", last.get("type", "?"))), float(last["p"]), int(last.get("n", 0))])
	return out


func _journal_lines(n: int) -> Array:
	var out := []
	if store == null or not store.has_method("journal_days") or not store.is_open():
		return out
	for day in store.journal_days(2):
		var rows: Array = store.journal_for_day(int(day["day"]))
		for i in range(rows.size() - 1, -1, -1):
			var r: Dictionary = rows[i]
			out.push_front(str(r["text"]) + (" (simulé)" if bool(r.get("simulated", false)) else ""))
			if out.size() >= n:
				return out
	return out


func _render() -> void:
	_emo_bars.set_rows(data["emotions"])
	_need_bars.set_rows(data["needs"])
	var lines := PackedStringArray()
	lines.append("Intention : " + (str(data["intention"]) if str(data["intention"]) != "" else "—"))
	var opts: Array = data["options"]
	if opts.size() == 1 and opts[0].size() > 2:
		# L'esprit n'expose que son dernier choix : on l'affiche tel quel, avec le nombre de candidats.
		lines.append("Dernier choix : %s — %s (parmi %d options)" % [opts[0][0], _pct(float(opts[0][1])), int(opts[0][2])])
	elif opts.is_empty():
		lines.append("Options : —")
	else:
		lines.append("Meilleures options :")
		for o in opts:
			lines.append("  · %s — %s" % [o[0], _pct(float(o[1]))])
	var cur := "Curiosité : %s" % _num(float(data["curiosity"]))
	if float(data["progress"]) >= 0.0:
		cur += " · progrès : %s" % _num(float(data["progress"]))
	if float(data["known_fraction"]) >= 0.0:
		cur += " · monde connu : " + _pct(float(data["known_fraction"]))
	lines.append(cur)
	lines.append("Erreur du modèle d'effets : " + (_num(float(data["model_error"]), 3) if float(data["model_error"]) >= 0.0 else "—"))
	if int(data["jump_trials"]) == 0:
		lines.append("Saut : pas encore essayé")
	else:
		lines.append("Saut : %s de réussite (%d essais)" % [_pct(maxf(float(data["jump_success"]), 0.0)), int(data["jump_trials"])])
	var names: Array = data["names"]
	lines.append("Noms appris : " + (", ".join(PackedStringArray(names.slice(0, 8))) if not names.is_empty() else "aucun pour l'instant"))
	if int(data["language_level"]) >= 0:
		lines.append("Langage : niveau %d/4 (%s) · %d mots connus dont %d appris" % [int(data["language_level"]),
			Language.LEVEL_NAMES[int(data["language_level"])], int(data["words_known"]), int(data["words_learned"])])
	_text.text = "\n".join(lines)
	var jl := PackedStringArray()
	for l in _journal_cache:
		jl.append("• " + str(l))
	_journal.text = "Journal :\n" + ("\n".join(jl) if not jl.is_empty() else "—")


## « 42 % » avec une espace insécable (le signe ne passe jamais seul à la ligne).
static func _pct(v: float) -> String:
	return "%d\u00a0%%" % int(round(v * 100.0))


static func _num(v: float, digits := 2) -> String:
	return (("%." + str(digits) + "f") % v).replace(".", ",")


static func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
