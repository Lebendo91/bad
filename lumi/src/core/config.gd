extends Node
## Réglages de l'application (autoload « Config »).
##
## Fichier : user://lumi/settings.cfg. L'utilisateur n'a rien à configurer pour démarrer ;
## ce fichier permet seulement d'ajuster la qualité, l'échelle du temps ou le modèle local.

const SETTINGS_PATH := "user://lumi/settings.cfg"

const QUALITY_PRESETS := {
	"low": {
		"render_scale": 0.7, "msaa": 0, "tuft_density": 0.35, "view_far": 75.0,
		"fog_far": 70.0, "max_fps": 30, "ambient_life": 0.5,
	},
	"medium": {
		"render_scale": 0.85, "msaa": 1, "tuft_density": 0.7, "view_far": 110.0,
		"fog_far": 95.0, "max_fps": 60, "ambient_life": 0.8,
	},
	"high": {
		"render_scale": 1.0, "msaa": 2, "tuft_density": 1.0, "view_far": 140.0,
		"fog_far": 115.0, "max_fps": 60, "ambient_life": 1.0,
	},
}

const DEFAULTS := {
	"general": {"language": "fr"},
	"time": {
		# 1.0 = l'horloge du monde suit l'heure réelle locale. Une valeur plus grande accélère.
		"time_scale": 1.0,
		# Simulation hors ligne : au-delà de cette durée, l'absence est résumée.
		"offline_cap_hours": 168.0,
	},
	"graphics": {"quality": "auto", "show_fps": false},
	"audio": {"master_db": 0.0, "ambience_db": -6.0, "sfx_db": -4.0, "voice_db": -8.0},
	"llm": {
		# auto : utilise llama-server si l'exécutable et un modèle .gguf sont présents.
		# none : pas de modèle de langage (réponses simples tirées de l'état et de la mémoire).
		# external : serveur local compatible OpenAI déjà lancé (Ollama, LM Studio...).
		"backend": "auto",
		"server_exe": "",
		"model": "",
		"external_url": "http://127.0.0.1:11434/v1",
		"external_model": "",
		"threads": 4,
		"context": 3072,
		"max_tokens": 90,
		"temperature": 0.75,
		"timeout_s": 60.0,
		"gpu_layers": 0,
	},
	"brain": {"perception_hz": 5.0, "decision_hz": 1.0, "learning": true},
	"debug": {"insight_overlay": false},
}

var _cfg := ConfigFile.new()
var first_run := false


func _enter_tree() -> void:
	DirAccess.make_dir_recursive_absolute("user://lumi")
	var err := _cfg.load(SETTINGS_PATH)
	if err != OK:
		first_run = true
	# Compléter les clés manquantes sans écraser les choix de l'utilisateur.
	var changed := false
	for section in DEFAULTS:
		for key in DEFAULTS[section]:
			if not _cfg.has_section_key(section, key):
				_cfg.set_value(section, key, DEFAULTS[section][key])
				changed = true
	if changed:
		save()


func get_value(section: String, key: String) -> Variant:
	if _cfg.has_section_key(section, key):
		return _cfg.get_value(section, key)
	return DEFAULTS.get(section, {}).get(key)


func set_value(section: String, key: String, value: Variant) -> void:
	_cfg.set_value(section, key, value)


func save() -> void:
	var err := _cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("Config: échec d'écriture des réglages (%d)" % err)


func time_scale() -> float:
	return maxf(0.0, float(get_value("time", "time_scale")))


## Préréglage de qualité effectif ("low", "medium" ou "high").
func quality_name() -> String:
	var q := str(get_value("graphics", "quality"))
	if QUALITY_PRESETS.has(q):
		return q
	return detect_quality()


func quality() -> Dictionary:
	return QUALITY_PRESETS[quality_name()]


## Choix automatique selon l'adaptateur graphique. Iris Xe et iGPU => « medium ».
func detect_quality() -> String:
	if DisplayServer.get_name() == "headless":
		return "low"
	var adapter := (RenderingServer.get_video_adapter_vendor() + " " + RenderingServer.get_video_adapter_name()).to_lower()
	if adapter.contains("llvmpipe") or adapter.contains("swiftshader") or adapter.contains("software") or adapter.contains("lavapipe"):
		return "low"
	if adapter.contains("intel") or adapter.contains("uhd") or adapter.contains("iris"):
		return "medium"
	return "high"


## Résout un chemin relatif à côté de l'exécutable (version exportée) ou du projet (éditeur).
func resolve_runtime_path(path: String) -> String:
	if path.is_empty():
		return ""
	if path.is_absolute_path() and not path.begins_with("res://") and not path.begins_with("user://"):
		return path
	if path.begins_with("res://") or path.begins_with("user://"):
		return ProjectSettings.globalize_path(path)
	return base_runtime_dir().path_join(path)


func base_runtime_dir() -> String:
	if OS.has_feature("editor") or not OS.has_feature("template"):
		return ProjectSettings.globalize_path("res://")
	return OS.get_executable_path().get_base_dir()
