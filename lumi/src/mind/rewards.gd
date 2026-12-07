class_name Rewards
extends RefCounted
## Récompense multi-canal d'une option terminée, avec garde-fous contre la maximisation
## artificielle (« reward hacking ») :
## - chaque canal positif s'habitue par clé (répéter la même expérience rapporte de moins en moins) ;
## - chaque canal positif est plafonné par fenêtre glissante de WINDOW secondes ;
## - la curiosité passe par le PROGRÈS d'apprentissage (LearningProgress), jamais par l'erreur
##   brute : les canaux « error », « surprise » ou « prediction_error » sont refusés ;
## - les pénalités (échec, mouillé, frustration, fatigue) ne s'habituent pas.

const FORMAT := "lumi.rewards"
const VERSION := 1
const WEIGHTS := {"needs": 2.0, "learning": 0.6, "discovery": 0.5, "skill": 0.6, "social": 0.5,
	"sensory": 0.3, "success": 0.15, "failure": -0.25, "wet": -0.4, "frustration": -0.3, "fatigue": -0.2}
const HABITUATING := ["learning", "discovery", "skill", "social", "sensory", "success"]
const CAPS := {"needs": 3.0, "learning": 1.2, "discovery": 1.2, "skill": 1.0, "social": 1.0,
	"sensory": 0.6, "success": 0.5}
const FORBIDDEN := ["error", "surprise", "prediction_error", "raw_error"]
const WINDOW := 120.0
const HAB_TAU := 300.0
const HAB_K := 0.6
const TOTAL_MIN := -2.0
const TOTAL_MAX := 3.0

var totals := {}              ## canal -> somme effective depuis la naissance (statistiques)
var refused := 0              ## canaux interdits ou inconnus ignorés
var count := 0
var _hab := {}                ## "canal|clé" -> [n, t]
var _window := {}             ## canal -> [[t, valeur], …]


## raw : canal -> valeur brute (≈ 0..1, positive pour les gains, positive aussi pour l'intensité
## d'une pénalité). key : identité de l'expérience (ex. « interact:throw|12 »). Renvoie
## {total, parts: {canal: valeur effective}}.
func compute(raw: Dictionary, key: String, t: float) -> Dictionary:
	var parts := {}
	var total := 0.0
	for ch in raw:
		var c := str(ch)
		if c in FORBIDDEN or not WEIGHTS.has(c):
			refused += 1
			continue
		var x := float(raw[ch])
		if not is_finite(x) or x == 0.0:
			continue
		var v := float(WEIGHTS[c]) * x
		if v > 0.0:
			if c in HABITUATING:
				v *= _habituate(c + "|" + key, t)
			if CAPS.has(c):
				v = minf(v, maxf(0.0, float(CAPS[c]) - _window_sum(c, t)))
			if v > 0.0:
				(_window.get_or_add(c, []) as Array).append([t, v])
		else:
			v = maxf(v, -1.0)
		parts[c] = v
		totals[c] = float(totals.get(c, 0.0)) + v
		total += v
	count += 1
	return {"total": clampf(total, TOTAL_MIN, TOTAL_MAX), "parts": parts}


## Facteur d'habituation courant sans le modifier (pour prévoir).
func habituation(channel: String, key: String, t: float) -> float:
	var h: Array = _hab.get(channel + "|" + key, [0.0, t])
	return 1.0 / (1.0 + HAB_K * float(h[0]) * exp(-maxf(t - float(h[1]), 0.0) / HAB_TAU))


func _habituate(k: String, t: float) -> float:
	var h: Array = _hab.get(k, [0.0, t])
	var n := float(h[0]) * exp(-maxf(t - float(h[1]), 0.0) / HAB_TAU)
	_hab[k] = [n + 1.0, t]
	if _hab.size() > 512:
		for kk in _hab.keys():
			var hh: Array = _hab[kk]
			if float(hh[0]) * exp(-maxf(t - float(hh[1]), 0.0) / HAB_TAU) < 0.05:
				_hab.erase(kk)
	return 1.0 / (1.0 + HAB_K * n)


func _window_sum(c: String, t: float) -> float:
	var lst: Array = _window.get(c, [])
	while not lst.is_empty() and t - float(lst[0][0]) > WINDOW:
		lst.pop_front()
	var s := 0.0
	for e in lst:
		s += float(e[1])
	return s


func to_dict() -> Dictionary:
	return {"format": FORMAT, "version": VERSION, "totals": totals.duplicate(), "hab": _hab.duplicate(true),
		"window": _window.duplicate(true), "count": count}


func from_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	totals = (d.get("totals", {}) as Dictionary).duplicate()
	_hab = (d.get("hab", {}) as Dictionary).duplicate(true)
	_window = (d.get("window", {}) as Dictionary).duplicate(true)
	count = int(d.get("count", 0))
	return true
