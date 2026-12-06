class_name Mats
## Bibliothèque de matériaux partagés (peu de matériaux => peu de changements d'état GPU).

const TOON := preload("res://src/render/shaders/toon.gdshader")
const OUTLINE := preload("res://src/render/shaders/outline.gdshader")
const TERRAIN := preload("res://src/render/shaders/terrain.gdshader")
const WATER := preload("res://src/render/shaders/water.gdshader")
const FACE := preload("res://src/render/shaders/face.gdshader")
const BLOB := preload("res://src/render/shaders/blob_shadow.gdshader")
const GLOW := preload("res://src/render/shaders/glow_sprite.gdshader")

static var _cache := {}


## Matériau d'objet avec contour. width : multiplicateur d'épaisseur du trait (0 = sans contour).
static func toon(width := 1.0, sway := 0.0, hatch := 0.35) -> ShaderMaterial:
	var key := "toon_%.2f_%.2f_%.2f" % [width, sway, hatch]
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("sway", sway)
	m.set_shader_parameter("hatch_strength", hatch)
	if width > 0.0:
		m.next_pass = outline(width, sway)
	_cache[key] = m
	return m


static func outline(width := 1.0, sway := 0.0) -> ShaderMaterial:
	var key := "outline_%.2f_%.2f" % [width, sway]
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = OUTLINE
	m.set_shader_parameter("width", width)
	m.set_shader_parameter("sway", sway)
	_cache[key] = m
	return m


## Matériau lumineux (non partagé : l'intensité varie par objet).
static func glowing(color: Color, base := 0.0, night_glow := 0.6, width := 0.8) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TOON
	m.set_shader_parameter("emission", Vector4(color.r, color.g, color.b, base))
	m.set_shader_parameter("night_glow", night_glow)
	m.set_shader_parameter("hatch_strength", 0.0)
	if width > 0.0:
		m.next_pass = outline(width)
	return m


static func terrain() -> ShaderMaterial:
	if _cache.has("terrain"):
		return _cache["terrain"]
	var m := ShaderMaterial.new()
	m.shader = TERRAIN
	_cache["terrain"] = m
	return m


static func water(height_tex: Texture2D, rect: Rect2, level: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = WATER
	m.set_shader_parameter("height_tex", height_tex)
	m.set_shader_parameter("world_rect", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
	m.set_shader_parameter("water_level", level)
	m.render_priority = 1
	return m


static func blob_shadow(strength := 0.32) -> ShaderMaterial:
	var key := "blob_%.2f" % strength
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = BLOB
	m.set_shader_parameter("strength", strength)
	m.render_priority = -1
	_cache[key] = m
	return m


static func glow_sprite(color: Color, intensity := 1.0, night_only := true) -> ShaderMaterial:
	var key := "glow_%s_%.2f_%s" % [color.to_html(), intensity, night_only]
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = GLOW
	m.set_shader_parameter("glow_color", Vector4(color.r, color.g, color.b, 1.0))
	m.set_shader_parameter("intensity", intensity)
	m.set_shader_parameter("use_night", night_only)
	m.render_priority = 2
	_cache[key] = m
	return m


## Matériau du visage : propre à chaque personnage (paramètres animés).
static func face(radii: Vector3) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = FACE
	m.set_shader_parameter("head_radii", radii)
	m.next_pass = outline(1.15)
	return m
