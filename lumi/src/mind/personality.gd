class_name Personality
extends RefCounted
## Cinq traits lents (0..1) : curiosité, sociabilité, espièglerie, prudence, calme. Ils dérivent
## de ± STEP par événement marquant, bornés : beaucoup de compliments → sociabilité ↑, chutes dans
## l'eau → prudence ↑, découvertes → curiosité ↑… Ils fixent les lignes de base des émotions et
## pondèrent les utilités des options.

const FORMAT := "lumi.personality"
const VERSION := 1
const TRAITS := ["curiosity", "sociability", "playfulness", "caution", "calmness"]
const TRAITS_FR := {"curiosity": "curiosité", "sociability": "sociabilité", "playfulness": "espièglerie",
	"caution": "prudence", "calmness": "calme"}
const STEP := 0.002
const LO := 0.05
const HI := 0.95
## Événement marquant -> [[trait, sens], …]
const EVENT_EFFECTS := {
	"praise": [["sociability", 1.0]],
	"affection": [["sociability", 1.0]],
	"scold": [["sociability", -0.5], ["caution", 0.5]],
	"fell_in_water": [["caution", 1.0]],
	"bad_surprise": [["caution", 0.5]],
	"discovery": [["curiosity", 1.0]],
	"play": [["playfulness", 1.0]],
	"jump_success": [["playfulness", 0.5], ["caution", -0.5]],
	"jump_fail": [["caution", 0.5]],
	"frustration": [["calmness", -1.0]],
	"rested": [["calmness", 1.0]],
	"lonely": [["sociability", -0.5]],
	"boredom": [["curiosity", 0.5]],
}

var traits := {"curiosity": 0.7, "sociability": 0.6, "playfulness": 0.6, "caution": 0.35, "calmness": 0.5}
var drift_log: Array = []     ## [{t, trait, delta, reason}] (20 derniers)


func get_trait(name: String) -> float:
	return float(traits.get(name, 0.5))


func nudge(trait_name: String, direction: float, reason: String, t: float) -> void:
	if not traits.has(trait_name) or direction == 0.0:
		return
	var before := float(traits[trait_name])
	traits[trait_name] = clampf(before + STEP * clampf(direction, -1.0, 1.0), LO, HI)
	drift_log.append({"t": t, "trait": trait_name, "delta": float(traits[trait_name]) - before, "reason": reason})
	while drift_log.size() > 20:
		drift_log.pop_front()


## Applique un événement marquant (clé de EVENT_EFFECTS).
func on_event(event: String, t: float) -> void:
	for pair in EVENT_EFFECTS.get(event, []):
		nudge(str(pair[0]), float(pair[1]), event, t)


func as_dict() -> Dictionary:
	var d := {}
	for k in TRAITS:
		d[k] = snappedf(float(traits[k]), 0.0001)
	return d


func to_dict() -> Dictionary:
	return {"format": FORMAT, "version": VERSION, "traits": traits.duplicate(), "drift": drift_log.duplicate(true)}


func from_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	var tr: Dictionary = d.get("traits", {})
	for k in TRAITS:
		if tr.has(k):
			traits[k] = clampf(float(tr[k]), LO, HI)
	var dl: Variant = d.get("drift", [])
	drift_log = (dl as Array).duplicate(true) if dl is Array else []
	return true
