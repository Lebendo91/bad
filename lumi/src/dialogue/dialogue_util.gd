class_name DialogueUtil
extends RefCounted
## Outils partagés par le dialogue, le babillage et l'interface.
##
## Les autoloads (Events, Config, Log, SimClock) sont atteints par l'arbre de scène et non par
## leur nom global : ces scripts restent utilisables quand ils sont compilés avant que les
## autoloads n'existent (tests lancés avec « godot -s »).

const CONFIG_SCRIPT := "res://src/core/config.gd"

## Réglages facultatifs absents de Config.DEFAULTS (lus s'ils existent dans settings.cfg).
const EXTRA_LLM_DEFAULTS := {"startup_timeout_s": 180.0}

## Lettres accentuées -> lettres simples (comparaisons insensibles aux accents).
const ACCENTS := {
	"à": "a", "á": "a", "â": "a", "ä": "a", "ã": "a", "å": "a", "ç": "c",
	"é": "e", "è": "e", "ê": "e", "ë": "e", "í": "i", "ì": "i", "î": "i", "ï": "i",
	"ñ": "n", "ó": "o", "ò": "o", "ô": "o", "ö": "o", "õ": "o",
	"ú": "u", "ù": "u", "û": "u", "ü": "u", "ý": "y", "ÿ": "y", "œ": "oe", "æ": "ae",
}


static func autoload(node_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(NodePath(node_name))


## Émet un signal du bus Events (sans effet si le bus ou le signal n'existe pas).
static func emit_event(signal_name: StringName, args: Array = []) -> void:
	var ev := autoload("Events")
	if ev == null or not ev.has_signal(signal_name):
		return
	var call_args: Array = [signal_name]
	call_args.append_array(args)
	ev.callv("emit_signal", call_args)


static func connect_event(signal_name: StringName, callable: Callable) -> bool:
	var ev := autoload("Events")
	if ev == null or not ev.has_signal(signal_name):
		return false
	if not ev.is_connected(signal_name, callable):
		ev.connect(signal_name, callable)
	return true


static func disconnect_event(signal_name: StringName, callable: Callable) -> void:
	var ev := autoload("Events")
	if ev and ev.has_signal(signal_name) and ev.is_connected(signal_name, callable):
		ev.disconnect(signal_name, callable)


## level : "debug", "info", "warn" ou "error".
static func log_msg(level: String, tag: String, msg: String) -> void:
	var lg := autoload("Log")
	if lg and lg.has_method(level):
		lg.call(level, tag, msg)
	elif level == "warn" or level == "error":
		printerr("%s: %s" % [tag, msg])
	else:
		print("%s: %s" % [tag, msg])


# --- Réglages ---------------------------------------------------------------------------------

static func _config_defaults() -> Dictionary:
	var s := load(CONFIG_SCRIPT) as GDScript
	if s == null:
		return {}
	var d: Variant = s.get_script_constant_map().get("DEFAULTS", {})
	return d if d is Dictionary else {}


static func config_value(section: String, key: String, fallback: Variant = null) -> Variant:
	var cfg := autoload("Config")
	var v: Variant = null
	if cfg and cfg.has_method("get_value"):
		v = cfg.call("get_value", section, key)
	if v == null:
		v = _config_defaults().get(section, {}).get(key, fallback)
	return fallback if v == null else v


## Section « llm » complète (réglages de l'utilisateur complétés par les valeurs par défaut).
static func llm_settings() -> Dictionary:
	var out := {}
	var defaults: Dictionary = _config_defaults().get("llm", {})
	for k in defaults:
		out[k] = config_value("llm", k, defaults[k])
	for k in EXTRA_LLM_DEFAULTS:
		out[k] = config_value("llm", k, EXTRA_LLM_DEFAULTS[k])
	return out


static func base_runtime_dir() -> String:
	var cfg := autoload("Config")
	if cfg and cfg.has_method("base_runtime_dir"):
		return str(cfg.call("base_runtime_dir"))
	if OS.has_feature("editor") or not OS.has_feature("template"):
		return ProjectSettings.globalize_path("res://")
	return OS.get_executable_path().get_base_dir()


## Chemin relatif -> absolu, à côté de l'exécutable exporté ou du projet (même règle que Config).
static func resolve_runtime_path(path: String) -> String:
	if path.is_empty():
		return ""
	var cfg := autoload("Config")
	if cfg and cfg.has_method("resolve_runtime_path"):
		return str(cfg.call("resolve_runtime_path", path))
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	if path.is_absolute_path():
		return path
	return base_runtime_dir().path_join(path)


# --- Heure du monde ---------------------------------------------------------------------------

static func world_hours() -> float:
	var clock := autoload("SimClock")
	if clock and clock.has_method("hours"):
		return float(clock.call("hours"))
	var t := Time.get_time_dict_from_system()
	return float(t.hour) + float(t.minute) / 60.0


static func clock_text(h: float) -> String:
	h = fposmod(h, 24.0)
	return "%d h %02d" % [int(h), int(fmod(h, 1.0) * 60.0)]


static func day_part(h: float) -> String:
	h = fposmod(h, 24.0)
	if h < 5.0:
		return "la nuit"
	if h < 7.5:
		return "tôt le matin"
	if h < 12.0:
		return "le matin"
	if h < 14.0:
		return "vers midi"
	if h < 18.5:
		return "l'après-midi"
	if h < 21.5:
		return "le soir"
	return "la nuit"


# --- Texte --------------------------------------------------------------------------------------

## Minuscules sans accents (pour comparer des clés ou des mots).
static func fold(text: String) -> String:
	var out := ""
	for ch in text.to_lower():
		out += str(ACCENTS.get(ch, ch))
	return out


## Retire les caractères de contrôle, réduit les espaces, coupe à max_chars.
static func clean_line(text: String, max_chars := 200) -> String:
	var out := ""
	for ch in text:
		var c := ch.unicode_at(0)
		out += " " if c < 32 or c == 127 else ch
	while out.contains("  "):
		out = out.replace("  ", " ")
	out = out.strip_edges()
	if out.length() > max_chars:
		var cut := out.left(max_chars)
		var sp := cut.rfind(" ")
		out = (cut.left(sp) if sp > max_chars / 2 else cut).strip_edges() + "…"
	return out


static func capitalize_first(text: String) -> String:
	if text.is_empty():
		return text
	return text.left(1).to_upper() + text.substr(1)
