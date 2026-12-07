class_name Emotions
extends RefCounted
## Neuf émotions (0..1) : intensité, demi-vie, ligne de base (personnalité, besoins, heure) et
## liste des causes récentes. Elles naissent d'évaluations d'événements (impulse) et retombent
## vers leur ligne de base. Habituation : une même cause répétée produit des impulsions de plus
## en plus faibles (pas de réactions répétitives). L'humeur (valence −1..1, éveil 0..1) est
## écrite dans creature.mood par Mind. Aucune dépendance au monde : le temps est fourni.

const FORMAT := "lumi.emotions"
const VERSION := 1
const NAMES := ["curiosity", "joy", "sadness", "surprise", "frustration", "calm", "excitement",
	"attachment", "fatigue"]
const NAMES_FR := {"curiosity": "curiosité", "joy": "joie", "sadness": "tristesse", "surprise": "surprise",
	"frustration": "frustration", "calm": "calme", "excitement": "excitation", "attachment": "attachement",
	"fatigue": "fatigue"}
## Demi-vies (s) du retour à la ligne de base. L'attachement est lent (jours).
const HALF_LIFE := {"curiosity": 90.0, "joy": 45.0, "sadness": 240.0, "surprise": 4.0,
	"frustration": 60.0, "calm": 120.0, "excitement": 20.0, "attachment": 259200.0, "fatigue": 60.0}
const HAB_TAU := 180.0        ## s : l'habituation à une cause s'efface en ≈ 3 min
const HAB_K := 0.8            ## force de l'habituation (impulsion / (1 + k·n))
const MAX_CAUSES := 6
const CAUSE_TTL := 600.0      ## s : au-delà, une cause n'est plus citée

var level := {}
var baseline := {}
var causes := {}              ## émotion -> [{t, cause, amount}] (plus récente en dernier)
var valence := 0.1
var arousal := 0.3
var impulses := 0             ## statistique : impulsions reçues
var _hab := {}                ## "émotion|cause" -> [n, t]


func _init() -> void:
	for n in NAMES:
		level[n] = 0.0
		baseline[n] = 0.0
		causes[n] = []
	level["curiosity"] = 0.4
	level["joy"] = 0.25
	level["calm"] = 0.4
	level["attachment"] = 0.15
	baseline["attachment"] = 0.1


func get_level(e: String) -> float:
	return float(level.get(e, 0.0))


## Impulsion d'une évaluation. amount > 0 : monte vers 1 ; < 0 : descend vers 0.
## Renvoie l'impulsion effective (après habituation).
func impulse(e: String, amount: float, cause: String, t: float) -> float:
	if not level.has(e) or amount == 0.0:
		return 0.0
	var k := e + "|" + cause
	var h: Array = _hab.get(k, [0.0, t])
	var n := float(h[0]) * exp(-maxf(t - float(h[1]), 0.0) / HAB_TAU)
	var eff := amount / (1.0 + HAB_K * n)
	_hab[k] = [n + 1.0, t]
	var v := float(level[e])
	v = v + eff * (1.0 - v) if eff > 0.0 else v + eff * v
	level[e] = clampf(v, 0.0, 1.0)
	impulses += 1
	if absf(eff) >= 0.02:
		var lst: Array = causes[e]
		lst.append({"t": t, "cause": cause, "amount": snappedf(eff, 0.001)})
		while lst.size() > MAX_CAUSES:
			lst.pop_front()
	if _hab.size() > 256:
		_prune_habituation(t)
	return eff


## Facteur d'habituation courant (1 = cause fraîche, → 0 si très répétée).
func habituation(e: String, cause: String, t: float) -> float:
	var h: Array = _hab.get(e + "|" + cause, [0.0, t])
	var n := float(h[0]) * exp(-maxf(t - float(h[1]), 0.0) / HAB_TAU)
	return 1.0 / (1.0 + HAB_K * n)


## Lignes de base : traits (Personality.traits), besoins (Needs), nuit 0..1.
func update_baselines(traits: Dictionary, needs: Needs, night: float) -> void:
	var cur := float(traits.get("curiosity", 0.6))
	var soc := float(traits.get("sociability", 0.6))
	var play := float(traits.get("playfulness", 0.6))
	var calm_t := float(traits.get("calmness", 0.5))
	var wb := needs.wellbeing() if needs else 0.7
	var fat := get_level("fatigue")
	baseline["curiosity"] = clampf((0.12 + 0.35 * cur * (0.6 + 0.4 * (1.0 - needs.stimulation))) * (1.0 - 0.6 * fat), 0.0, 1.0)
	baseline["joy"] = clampf(0.06 + 0.18 * wb + 0.05 * play - 0.1 * fat, 0.0, 1.0)
	baseline["sadness"] = clampf(0.02 + 0.4 * pow(1.0 - needs.social, 2.0) * (0.5 + soc) + 0.12 * (1.0 - needs.comfort), 0.0, 1.0)
	baseline["surprise"] = 0.0
	baseline["frustration"] = 0.0
	baseline["calm"] = clampf((0.12 + 0.4 * calm_t * wb) * (1.0 - 0.4 * arousal) + 0.1 * night, 0.0, 1.0)
	baseline["excitement"] = clampf(0.03 + 0.08 * play * (1.0 - fat), 0.0, 1.0)
	# Fatigue : directement liée à l'énergie, un peu plus forte la nuit.
	baseline["fatigue"] = clampf((1.0 - needs.energy) * 1.1 + 0.2 * night - 0.08, 0.0, 1.0)


## Retour vers les lignes de base (dt en secondes), puis humeur.
func tick(dt: float) -> void:
	for n in NAMES:
		var b := float(baseline[n])
		var hl := float(HALF_LIFE[n])
		level[n] = b + (float(level[n]) - b) * pow(0.5, maxf(dt, 0.0) / hl)
	_update_mood()


func _update_mood() -> void:
	var g := func(e: String) -> float: return float(level[e])
	valence = clampf(0.8 * g.call("joy") + 0.3 * g.call("calm") + 0.2 * g.call("curiosity")
		+ 0.15 * g.call("attachment") - 0.9 * g.call("sadness") - 0.7 * g.call("frustration")
		- 0.25 * g.call("fatigue") + 0.05, -1.0, 1.0)
	arousal = clampf(0.25 + 0.5 * g.call("excitement") + 0.4 * g.call("surprise") + 0.25 * g.call("curiosity")
		+ 0.25 * g.call("frustration") + 0.1 * g.call("joy") - 0.3 * g.call("calm") - 0.45 * g.call("fatigue"), 0.0, 1.0)


## Température du choix softmax : curiosité et excitation l'élèvent (variété), fatigue et calme
## la baissent (choix plus conservateurs).
func temperature() -> float:
	var t := 0.12 * (1.0 + 1.2 * get_level("curiosity") + 1.0 * get_level("excitement")
		+ 0.4 * get_level("joy") - 0.8 * get_level("fatigue") - 0.4 * get_level("calm"))
	return clampf(t, 0.04, 0.4)


## Dictionnaire pour creature.mood (lu par l'animateur).
func mood() -> Dictionary:
	var d := {"valence": valence, "arousal": arousal}
	for n in NAMES:
		d[n] = float(level[n])
	return d


## [[émotion, intensité, cause la plus récente]] des n plus fortes (hors attachement).
func dominant(n := 2, t := INF) -> Array:
	var arr := []
	for e in NAMES:
		if e != "attachment":
			arr.append([e, float(level[e]), last_cause(e, t)])
	arr.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	return arr.slice(0, n)


func last_cause(e: String, t := INF) -> String:
	var lst: Array = causes.get(e, [])
	if lst.is_empty():
		return ""
	var c: Dictionary = lst[lst.size() - 1]
	if t != INF and t - float(c["t"]) > CAUSE_TTL:
		return ""
	return str(c["cause"])


func as_dict() -> Dictionary:
	var d := {}
	for n in NAMES:
		d[n] = snappedf(float(level[n]), 0.001)
	return d


func to_dict() -> Dictionary:
	return {"format": FORMAT, "version": VERSION, "level": level.duplicate(), "baseline": baseline.duplicate(),
		"causes": causes.duplicate(true), "valence": valence, "arousal": arousal}


func from_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	for n in NAMES:
		level[n] = clampf(float((d.get("level", {}) as Dictionary).get(n, level[n])), 0.0, 1.0)
		baseline[n] = clampf(float((d.get("baseline", {}) as Dictionary).get(n, baseline[n])), 0.0, 1.0)
		var c: Variant = (d.get("causes", {}) as Dictionary).get(n, [])
		causes[n] = (c as Array).duplicate(true) if c is Array else []
	valence = float(d.get("valence", valence))
	arousal = float(d.get("arousal", arousal))
	return true


func _prune_habituation(t: float) -> void:
	for k in _hab.keys():
		var h: Array = _hab[k]
		if float(h[0]) * exp(-maxf(t - float(h[1]), 0.0) / HAB_TAU) < 0.05:
			_hab.erase(k)
