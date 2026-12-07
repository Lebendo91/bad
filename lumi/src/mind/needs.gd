class_name Needs
extends RefCounted
## Besoins de Lumi, de 0 (manque) à 1 (comblé) : énergie, satiété, confort, lien social,
## stimulation. Les taux sont exprimés PAR HEURE de temps du monde ; ce sont des constantes
## documentées que la simulation hors ligne (OfflineSim) réutilise telles quelles.
## Aucune dépendance au monde ni aux autoloads : le temps est fourni par l'appelant.

const FORMAT := "lumi.needs"
const VERSION := 1
const HOUR := 3600.0
const NAMES := ["energy", "satiety", "comfort", "social", "stimulation"]
const NAMES_FR := {"energy": "énergie", "satiety": "satiété", "comfort": "confort",
	"social": "lien social", "stimulation": "stimulation"}

# --- Taux par heure (documentés, réutilisés par OfflineSim) ---------------------------------------
const ENERGY_AWAKE_REST := -0.05   ## éveillé, immobile ou assis
const ENERGY_WALK := -0.25         ## marche, action
const ENERGY_RUN := -0.6           ## course, sauts
const ENERGY_SLEEP := 0.35         ## endormi
const SATIETY_RATE := -0.08        ## faim de fond
const SOCIAL_RATE := -0.04         ## sans message du propriétaire
const STIM_RATE := -0.08           ## ennui de fond, éveillé
const STIM_SLEEP_TARGET := 0.6     ## le sommeil ramène la stimulation vers cette valeur
const STIM_SLEEP_RATE := 0.2
const COMFORT_WET := -0.9          ## × niveau de mouillé (0..1)
const COMFORT_RECOVER := 0.25      ## retour vers 1 quand Lumi est sec (× manque)
const COMFORT_COSY := 0.5          ## assis, allongé ou endormi dans un lieu douillet
# --- Apports ponctuels -----------------------------------------------------------------------------
const SOCIAL_MESSAGE := 0.05       ## par message du propriétaire
const SOCIAL_KIND_BONUS := 0.05    ## en plus si le message est bienveillant
const NUTRITION_GAIN := 0.35       ## satiété gagnée pour une nutrition observée de 1

var energy := 0.85
var satiety := 0.75
var comfort := 0.85
var social := 0.6
var stimulation := 0.6


## Avance le temps de dt secondes. ctx : pose ("stand", "walk", "run", "jump", "sit", "lie",
## "sleep", "act"), wet (0..1), cosy (bool : lieu douillet appris, soleil).
func tick(dt: float, ctx: Dictionary = {}) -> void:
	var h := maxf(dt, 0.0) / HOUR
	var pose := str(ctx.get("pose", "stand"))
	var e_rate := ENERGY_AWAKE_REST
	match pose:
		"sleep":
			e_rate = ENERGY_SLEEP
		"run", "jump":
			e_rate = ENERGY_RUN
		"walk", "act":
			e_rate = ENERGY_WALK
	energy += e_rate * h
	satiety += SATIETY_RATE * h
	social += SOCIAL_RATE * h
	if pose == "sleep":
		stimulation += (STIM_SLEEP_TARGET - stimulation) * minf(1.0, STIM_SLEEP_RATE * h * 10.0)
	else:
		stimulation += STIM_RATE * h
	var wet := clampf(float(ctx.get("wet", 0.0)), 0.0, 1.0)
	if wet > 0.05:
		comfort += COMFORT_WET * wet * h
	else:
		comfort += COMFORT_RECOVER * (1.0 - comfort) * h
	if bool(ctx.get("cosy", false)) and pose in ["sit", "lie", "sleep"]:
		comfort += COMFORT_COSY * h
	_clamp()


## Nourriture effectivement observée (effet « nourriture » d'un verbe, 0..1).
func eat(nutrition: float) -> float:
	var before := satiety
	satiety += NUTRITION_GAIN * clampf(nutrition, 0.0, 1.0)
	_clamp()
	return satiety - before


## Message du propriétaire ; sentiment −1..1.
func social_contact(sentiment: float) -> float:
	var before := social
	social += SOCIAL_MESSAGE + SOCIAL_KIND_BONUS * maxf(sentiment, 0.0)
	_clamp()
	return social - before


## Nouveauté, progrès (> 0) ou répétition (< 0).
func stimulate(amount: float) -> void:
	stimulation += amount
	_clamp()


func adjust(need: String, amount: float) -> void:
	if need in NAMES:
		set(need, float(get(need)) + amount)
		_clamp()


func value(need: String) -> float:
	return float(get(need)) if need in NAMES else 1.0


## Urgence 0..1 (quadratique : un besoin à moitié comblé est encore peu pressant).
func urgency(need: String) -> float:
	var d := 1.0 - value(need)
	return d * d


func most_urgent() -> String:
	var best := ""
	var bu := -1.0
	for n in NAMES:
		var u := urgency(n)
		if u > bu:
			bu = u
			best = n
	return best


## Bien-être global 0..1.
func wellbeing() -> float:
	var s := 0.0
	for n in NAMES:
		s += value(n)
	return s / float(NAMES.size())


func as_dict() -> Dictionary:
	var d := {}
	for n in NAMES:
		d[n] = snappedf(value(n), 0.001)
	return d


func to_dict() -> Dictionary:
	var d := {}
	for n in NAMES:
		d[n] = value(n)
	d["format"] = FORMAT
	d["version"] = VERSION
	return d


func from_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	for n in NAMES:
		if d.has(n):
			set(n, float(d[n]))
	_clamp()
	return true


func _clamp() -> void:
	energy = clampf(energy, 0.0, 1.0)
	satiety = clampf(satiety, 0.0, 1.0)
	comfort = clampf(comfort, 0.0, 1.0)
	social = clampf(social, 0.0, 1.0)
	stimulation = clampf(stimulation, 0.0, 1.0)
