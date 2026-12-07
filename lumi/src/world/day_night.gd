class_name DayNight
extends Node3D
## Cycle du jour et de la nuit : ciel, lumière « illustrée », brume, vent, lanterne.
##
## Crée son WorldEnvironment (ciel sky.gdshader, tonemap linéaire, sans glow, SSAO ni brouillard
## du moteur) et écrit toutes les 0,1 s les variables globales des shaders (lumi_*, voir
## lumi_common.gdshaderinc) depuis l'heure du monde (SimClock) ou une heure forcée.
## Toutes les couleurs sont des valeurs sRGB passées en Vector4.

const SKY_SHADER := preload("res://src/render/shaders/sky.gdshader")
const Clock := preload("res://src/core/sim_clock.gd")
const PERIOD := 0.1
const LAMP_COLOR := Color(0.62, 0.5, 0.3)  # chaude et douce : ajoutée à l'albédo, ne doit pas brûler
const LAMP_RADIUS := 6.0

## Ambiances (sRGB) : jour blanc chaud aux ombres lavande, crépuscule pêche et rose,
## nuit indigo douce (jamais noire).
const DAY := {"sun": Color(1.0, 0.97, 0.9), "sky": Color(0.93, 0.95, 0.96), "ground": Color(0.9, 0.86, 0.78),
	"shadow": Color(0.78, 0.74, 0.86), "fog": Color(0.968, 0.945, 0.89)}
const DUSK := {"sun": Color(1.0, 0.86, 0.76), "sky": Color(0.98, 0.87, 0.85), "ground": Color(0.93, 0.82, 0.75),
	"shadow": Color(0.8, 0.7, 0.84), "fog": Color(0.985, 0.885, 0.84)}
const NIGHT := {"sun": Color(0.6, 0.64, 0.86), "sky": Color(0.42, 0.45, 0.64), "ground": Color(0.34, 0.34, 0.46),
	"shadow": Color(0.46, 0.47, 0.66), "fog": Color(0.37, 0.39, 0.53)}

## Vent courant, partagé avec les systèmes qui n'ont pas accès au monde (particules).
static var shared_wind := 0.5
static var shared_wind_dir := Vector3(0.83, 0.0, 0.56)

var world                       ## World (non typé)
var night := 0.0                ## 0 jour … 1 nuit
var daylight := 1.0
var dusk := 0.0                 ## facteur crépuscule / aube (0..1)
var wind := 0.5                 ## 0,2 … 0,9
var wind_dir := Vector3(0.83, 0.0, 0.56)
var hours := 12.0
var sun_dir := Vector3(0.35, 0.8, 0.45)    ## direction de la lumière (soleil, ou lune la nuit)
var moon_dir := Vector3(-0.3, 0.6, -0.4)
var fog_color := Color(0.968, 0.945, 0.89)
var globals := {}               ## dernières valeurs écrites (nom -> valeur)
var environment: Environment
var world_environment: WorldEnvironment
var sky_material: ShaderMaterial

var _forced := -1.0
var _acc := 0.0
var _lamp_pos := Vector3(0.0, -100.0, 0.0)
var _lamp_on := false
var _fog_far := 95.0
var _wind_smooth := -1.0


func setup(w) -> void:
	world = w
	_fog_far = float(Config.quality().get("fog_far", 95.0))
	if world_environment == null:
		_build_environment()
	update_now()


## Heure forcée (tests, captures) ; une valeur négative rend la main à l'horloge du monde.
func force_hours(h: float) -> void:
	_forced = fposmod(h, 24.0) if h >= 0.0 else -1.0
	update_now()


## Lanterne : position de la lumière chaude et état (allumée ou non).
func set_lamp(pos: Vector3, on: bool) -> void:
	_lamp_pos = pos
	_lamp_on = on
	_write_lamp()


func _process(delta: float) -> void:
	_acc += delta
	if _acc >= PERIOD:
		_acc = fmod(_acc, PERIOD)
		update_now()


## Recalcule tout depuis l'heure et écrit les variables globales.
func update_now() -> void:
	hours = _forced if _forced >= 0.0 else SimClock.hours()
	daylight = Clock.daylight_at(hours)
	night = 1.0 - daylight
	var sun := Clock.sun_direction_at(hours)
	moon_dir = Clock.moon_direction_at(hours)
	# Crépuscule : soleil bas sur l'horizon, s'éteint quand la nuit est installée.
	dusk = clampf((1.0 - smoothstep(0.1, 0.42, sun.y)) * clampf(daylight * 2.2, 0.0, 1.0), 0.0, 1.0)
	# La lumière passe du soleil à la lune quand le disque du soleil a disparu du ciel.
	var light := sun.lerp(moon_dir, smoothstep(0.92, 1.0, night))
	light.y = maxf(light.y, 0.06)
	sun_dir = light.normalized()
	var wn := night
	var wk := dusk * (1.0 - night)
	var wd := maxf(0.0, 1.0 - wn - wk)
	fog_color = _blend("fog", wd, wk, wn)
	_update_wind()
	_set_g("lumi_sun_dir", sun_dir)
	_set_g("lumi_sun_color", _v4(_blend("sun", wd, wk, wn)))
	_set_g("lumi_sky_color", _v4(_blend("sky", wd, wk, wn)))
	_set_g("lumi_ground_color", _v4(_blend("ground", wd, wk, wn)))
	_set_g("lumi_shadow_tint", _v4(_blend("shadow", wd, wk, wn)))
	_set_g("lumi_fog_color", _v4(fog_color))
	_set_g("lumi_fog_near", lerpf(30.0, 24.0, night))
	_set_g("lumi_fog_far", lerpf(_fog_far, _fog_far * 0.82, night))
	_set_g("lumi_night", night)
	_set_g("lumi_wind", wind)
	_set_g("lumi_light_level", lerpf(0.32, 1.0, daylight))
	_write_lamp()
	if sky_material:
		sky_material.set_shader_parameter("dusk", dusk)
		sky_material.set_shader_parameter("moon_dir", moon_dir)


func _blend(key: String, wd: float, wk: float, wn: float) -> Color:
	var a: Color = DAY[key]
	var b: Color = DUSK[key]
	var c: Color = NIGHT[key]
	return Color(a.r * wd + b.r * wk + c.r * wn, a.g * wd + b.g * wk + c.g * wn, a.b * wd + b.b * wk + c.b * wn, 1.0)


func _write_lamp() -> void:
	var k := (0.25 + 0.75 * night) if _lamp_on else 0.0
	_set_g("lumi_lamp_pos", _lamp_pos if _lamp_on else Vector3(0.0, -100.0, 0.0))
	_set_g("lumi_lamp_color", Vector4(LAMP_COLOR.r, LAMP_COLOR.g, LAMP_COLOR.b, k))
	_set_g("lumi_lamp_radius", LAMP_RADIUS)


## Vent : bruit lisse 0,2–0,9 qui évolue sur quelques minutes, direction qui tourne lentement.
func _update_wind() -> void:
	var t := SimClock.world_time
	var n := MathX.fbm(t / 140.0, 3.7, 2, 91)
	var g := MathX.value_noise(t / 11.0, 8.1, 92)
	var target := clampf(0.2 + 0.7 * clampf((n - 0.5) * 2.2 + 0.5, 0.0, 1.0) + (g - 0.5) * 0.08, 0.2, 0.9)
	_wind_smooth = target if _wind_smooth < 0.0 else MathX.damp(_wind_smooth, target, 0.8, PERIOD)
	wind = _wind_smooth
	var ang := 0.6 + (MathX.fbm(t / 420.0, 17.3, 2, 93) - 0.5) * 3.0
	wind_dir = Vector3(cos(ang), 0.0, sin(ang))
	shared_wind = wind
	shared_wind_dir = wind_dir


func _set_g(name: String, value: Variant) -> void:
	globals[name] = value
	RenderingServer.global_shader_parameter_set(name, value)


static func _v4(c: Color) -> Vector4:
	return Vector4(c.r, c.g, c.b, c.a)


func _build_environment() -> void:
	sky_material = ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.tonemap_exposure = 1.0
	environment.glow_enabled = false
	environment.ssao_enabled = false
	environment.ssil_enabled = false
	environment.ssr_enabled = false
	environment.sdfgi_enabled = false
	environment.fog_enabled = false
	environment.volumetric_fog_enabled = false
	environment.adjustment_enabled = false
	world_environment = WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)
