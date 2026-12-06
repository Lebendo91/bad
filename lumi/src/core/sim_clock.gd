extends Node
## Horloge du monde (autoload « SimClock »).
##
## Le temps du monde est exprimé en secondes « locales » (heure Unix + décalage du fuseau),
## ce qui donne directement l'heure du jour. Avec time_scale = 1, le monde suit l'heure réelle :
## s'il fait nuit chez l'utilisateur, il fait nuit chez Lumi.

signal hour_changed(hour: int)
signal day_changed(day: int)
signal phase_changed(phase: String)

const DAY := 86400.0

var world_time := 0.0          ## secondes locales (float64)
var birth_time := 0.0          ## world_time de la naissance
var time_scale := 1.0
var paused := false

var _last_hour := -1
var _last_day := -1
var _last_phase := ""


func _ready() -> void:
	time_scale = Config.time_scale()
	if world_time == 0.0:
		reset_to_now()


## Place l'horloge sur l'heure locale réelle (premier lancement).
func reset_to_now() -> void:
	world_time = local_now()
	if birth_time == 0.0:
		birth_time = world_time
	_emit_changes(true)


static func local_now() -> float:
	var bias_min := int(Time.get_time_zone_from_system().get("bias", 0))
	return Time.get_unix_time_from_system() + bias_min * 60.0


static func real_unix() -> float:
	return Time.get_unix_time_from_system()


func _process(delta: float) -> void:
	if paused:
		return
	advance(delta)


func advance(real_dt: float) -> void:
	world_time += real_dt * time_scale
	_emit_changes(false)


func set_world_time(t: float) -> void:
	world_time = t
	_emit_changes(false)


func hours() -> float:
	return fposmod(world_time, DAY) / 3600.0


func hours_at(t: float) -> float:
	return fposmod(t, DAY) / 3600.0


func day_index() -> int:
	return int(floor(world_time / DAY))


func age_days() -> float:
	return maxf(0.0, (world_time - birth_time) / DAY)


## 0 la nuit, 1 en plein jour, transitions douces à l'aube et au crépuscule.
func daylight() -> float:
	return daylight_at(hours())


static func daylight_at(h: float) -> float:
	return smoothstep(5.5, 7.5, h) * (1.0 - smoothstep(18.75, 20.75, h))


func phase() -> String:
	return phase_at(hours())


static func phase_at(h: float) -> String:
	if h < 5.5 or h >= 21.0:
		return "night"
	if h < 7.5:
		return "dawn"
	if h < 18.5:
		return "day"
	return "dusk"


func is_night() -> bool:
	return phase() == "night"


## Direction vers le soleil (normalisée). Lever à l'est (+X), coucher à l'ouest (-X), midi au sud (+Z).
func sun_direction() -> Vector3:
	return sun_direction_at(hours())


static func sun_direction_at(h: float) -> Vector3:
	var t := (h - 6.0) / 14.0   # 6 h -> 0, 20 h -> 1
	var a := PI * t
	var elevation := sin(a) * 0.9
	var d := Vector3(cos(a), elevation, 0.55 * absf(sin(a)) + 0.15)
	if d.y < 0.08:
		d.y = 0.08
	return d.normalized()


## Direction de la lune la nuit (arc décalé de 12 h).
static func moon_direction_at(h: float) -> Vector3:
	return sun_direction_at(fposmod(h + 12.0, 24.0))


func _emit_changes(force: bool) -> void:
	var h := int(hours())
	var d := day_index()
	var p := phase()
	if force or h != _last_hour:
		_last_hour = h
		hour_changed.emit(h)
	if force or d != _last_day:
		if _last_day != -1 or force:
			day_changed.emit(d)
		_last_day = d
	if force or p != _last_phase:
		_last_phase = p
		phase_changed.emit(p)


func to_dict() -> Dictionary:
	return {"world_time": world_time, "birth_time": birth_time, "saved_real_unix": real_unix()}


func from_dict(d: Dictionary) -> void:
	world_time = float(d.get("world_time", local_now()))
	birth_time = float(d.get("birth_time", world_time))
	_emit_changes(true)


## Texte lisible de l'heure du monde (« 14 h 05 »).
func clock_text() -> String:
	var h := hours()
	return "%d h %02d" % [int(h), int(fmod(h, 1.0) * 60.0)]
