class_name LumiTheme
extends RefCounted
## Style commun de l'interface de Lumi : papier crème, encre brune, police Delius.
## Aucun élément de jeu vidéo classique : couleurs douces, traits fins, coins arrondis.

const FONT_PATH := "res://assets/fonts/delius-latin-400-normal.woff2"
const INK := Color("5b4a44")
const INK_DARK := Color("3b2e2a")
const PAPER := Color("f7f1e3")
const PAPER_LIGHT := Color("fbf8f1")
const OWNER_TINT := Color("f7c9a8")   ## pêche (Palette.PEACH)
const LUMI_TINT := Color("bfe3cf")    ## menthe (Palette.MINT)

static var _font: Font = null


static func font() -> Font:
	if _font == null:
		_font = load(FONT_PATH) as Font if ResourceLoader.exists(FONT_PATH) else ThemeDB.fallback_font
	return _font


static func flat(bg: Color, radius := 10, border := 0, border_color := Color.TRANSPARENT,
		margin := Vector4(8, 4, 8, 4)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border)
	sb.border_color = border_color
	sb.anti_aliasing = true
	sb.content_margin_left = margin.x
	sb.content_margin_top = margin.y
	sb.content_margin_right = margin.z
	sb.content_margin_bottom = margin.w
	return sb


## Thème du panneau de discussion (étiquettes, champ de saisie, barre de défilement).
static func panel_theme(font_size := 14) -> Theme:
	var th := Theme.new()
	th.default_font = font()
	th.default_font_size = font_size
	th.set_color("font_color", "Label", Color(INK_DARK, 0.92))
	var field := flat(Color(PAPER_LIGHT, 0.75), 10, 1, Color(INK, 0.28), Vector4(10, 5, 10, 5))
	var focus := flat(Color(PAPER_LIGHT, 0.92), 10, 1, Color(INK, 0.62), Vector4(10, 5, 10, 5))
	th.set_stylebox("normal", "LineEdit", field)
	th.set_stylebox("focus", "LineEdit", focus)
	th.set_stylebox("read_only", "LineEdit", field)
	th.set_color("font_color", "LineEdit", INK_DARK)
	th.set_color("font_placeholder_color", "LineEdit", Color(INK, 0.5))
	th.set_color("caret_color", "LineEdit", INK)
	th.set_color("selection_color", "LineEdit", Color(OWNER_TINT, 0.6))
	th.set_color("font_selected_color", "LineEdit", INK_DARK)
	th.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	var grab := flat(Color(INK, 0.22), 3, 0, Color.TRANSPARENT, Vector4(2, 0, 2, 0))
	var grab_hi := flat(Color(INK, 0.38), 3, 0, Color.TRANSPARENT, Vector4(2, 0, 2, 0))
	th.set_stylebox("grabber", "VScrollBar", grab)
	th.set_stylebox("grabber_highlight", "VScrollBar", grab_hi)
	th.set_stylebox("grabber_pressed", "VScrollBar", grab_hi)
	th.set_stylebox("scroll", "VScrollBar", flat(Color(INK, 0.05), 3, 0, Color.TRANSPARENT, Vector4(2, 0, 2, 0)))
	th.set_stylebox("scroll_focus", "VScrollBar", StyleBoxEmpty.new())
	return th
