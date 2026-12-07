class_name PaperCard
extends Control
## Fond « papier » dessiné par shader (paper_card.gdshader) : carte crème, bord d'encre,
## ombre douce, grain, pointe facultative. Le dessin déborde du rectangle (ombre, pointe).

const SHADER := preload("res://src/ui/paper_card.gdshader")
const PAD := 14.0

var fill := Color(LumiTheme.PAPER_LIGHT, 0.9)
var ink := Color(LumiTheme.INK, 0.72)
var radius := 14.0
var border := 1.4
var shadow_alpha := 0.10
var pointer := false
var pointer_tip := Vector2.ZERO       ## position locale de la pointe (sous le corps)
var pointer_half_width := 8.0

var _mat := ShaderMaterial.new()


func _init() -> void:
	_mat.shader = SHADER
	material = _mat
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	var extra := maxf(0.0, pointer_tip.y - size.y) if pointer else 0.0
	_mat.set_shader_parameter("box_size", size)
	_mat.set_shader_parameter("radius", minf(radius, minf(size.x, size.y) * 0.5))
	_mat.set_shader_parameter("border", border)
	_mat.set_shader_parameter("fill", Vector4(fill.r, fill.g, fill.b, fill.a))
	_mat.set_shader_parameter("ink", Vector4(ink.r, ink.g, ink.b, ink.a))
	_mat.set_shader_parameter("shadow", Vector4(0.231, 0.18, 0.165, shadow_alpha))
	_mat.set_shader_parameter("pointer_on", 1.0 if pointer else 0.0)
	_mat.set_shader_parameter("pointer_tip", pointer_tip)
	_mat.set_shader_parameter("pointer_half_w", pointer_half_width)
	draw_rect(Rect2(Vector2(-PAD, -PAD), size + Vector2(PAD * 2.0, PAD * 2.0 + extra)), Color.WHITE)
