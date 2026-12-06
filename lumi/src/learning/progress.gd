class_name LearningProgress
extends RefCounted
## Progrès d'apprentissage par région (Oudeyer & Kaplan, « Intelligent Adaptive Curiosity »).
##
## Une région est une clé texte, typiquement verbe + concept (region_key("push", 3)).
## Pour chaque région on garde les 2·window dernières erreurs de prédiction (mesurées avant
## apprentissage). Le progrès est la baisse de l'erreur moyenne entre la fenêtre ancienne et
## la fenêtre récente, diminuée d'une marge statistique (noise_z écarts-types de la
## différence) et rapportée à (erreur ancienne + error_floor) : PA ∈ [0, 1]. Pour les petites
## erreurs le progrès est donc quasi absolu (pas de récompense pour polir ce qui est su).
##
## Récompense intrinsèque d'une expérience :
##   r = clamp(progress_weight·PA + novelty_weight / sqrt(1 + n), 0, max_reward) · (1 − lassitude)
## - nouveauté : décroît avec le nombre n d'expériences dans la région ;
## - ce qui est maîtrisé (erreur stable) ne progresse plus : PA -> 0, donc r -> 0 ;
## - ce qui est aléatoire (erreur bruitée sans baisse réelle) reste sous la marge : PA ≈ 0 ;
## - lassitude (habituation) : chaque visite la rapproche de 1, elle retombe lentement quand
##   la région est délaissée (constante recovery_time, en nombre d'expériences).
## Ces trois garde-fous empêchent de « farmer » la récompense en répétant une expérience.

const VERSION := 1
const FORMAT := "lumi.progress"

var window := 10
var progress_weight := 1.0
var novelty_weight := 0.35
var max_reward := 1.0
var error_floor := 0.02         ## erreur de référence (MSE, RMSE ≈ 0,14 par effet) : affiner
                                ## une erreur déjà petite (0,003 -> 0,001) ne compte presque pas
var noise_z := 1.0              ## marge : baisse comptée au-delà de z écarts-types
var habituation_rate := 0.03    ## part de la distance à 1 gagnée par la lassitude à chaque visite
var recovery_time := 200.0      ## la lassitude est divisée par e après ce nombre d'expériences ailleurs
var clock := 0                  ## nombre total d'expériences enregistrées

## clé -> {"e": PackedFloat32Array, "n": int, "b": float, "t": int, "r": float}
var _regions := {}


static func region_key(verb: String, concept_id: int) -> String:
	return "%s|%d" % [verb, concept_id]


## Enregistre l'erreur de prédiction d'une expérience ; renvoie la récompense intrinsèque.
func record(region: String, error: float) -> float:
	clock += 1
	if not _regions.has(region):
		_regions[region] = {"e": PackedFloat32Array(), "n": 0, "b": 0.0, "t": clock, "r": 0.0}
	var st: Dictionary = _regions[region]
	var b := _boredom_now(st)
	var e: PackedFloat32Array = st["e"]
	e.append(maxf(error, 0.0))
	if e.size() > 2 * window:
		e = e.slice(e.size() - 2 * window)
	st["e"] = e
	st["n"] = int(st["n"]) + 1
	var raw := progress_weight * _lp(e) + novelty_weight / sqrt(1.0 + float(st["n"]))
	var reward := clampf(raw, 0.0, max_reward) * (1.0 - b)
	st["b"] = b + habituation_rate * (1.0 - b)
	st["t"] = clock
	st["r"] = reward
	return reward


## Progrès d'apprentissage (≥ 0, sans dimension, ≤ 1) de la région.
func progress(region: String) -> float:
	if not _regions.has(region):
		return 0.0
	return _lp(_regions[region]["e"])


## Nouveauté : 1 pour une région inconnue, puis 1/sqrt(1 + n).
func novelty(region: String) -> float:
	return 1.0 / sqrt(1.0 + float(count(region)))


func count(region: String) -> int:
	return int(_regions[region]["n"]) if _regions.has(region) else 0


## Lassitude actuelle (0..1) de la région.
func boredom(region: String) -> float:
	return _boredom_now(_regions[region]) if _regions.has(region) else 0.0


## Intérêt prospectif : récompense attendue d'une prochaine expérience dans la région
## (sert à choisir les expériences ; ne modifie rien).
func interest(region: String) -> float:
	var raw := progress_weight * progress(region) + novelty_weight * novelty(region)
	return clampf(raw, 0.0, max_reward) * (1.0 - boredom(region))


## Erreur moyenne de la fenêtre récente ; −1 si la région est inconnue.
func recent_error(region: String) -> float:
	if not _regions.has(region):
		return -1.0
	var e: PackedFloat32Array = _regions[region]["e"]
	if e.is_empty():
		return -1.0
	var h := mini(window, e.size())
	var s := 0.0
	for i in range(e.size() - h, e.size()):
		s += e[i]
	return s / float(h)


func last_reward(region: String) -> float:
	return float(_regions[region]["r"]) if _regions.has(region) else 0.0


func regions() -> Array:
	return _regions.keys()


## Les n régions les plus intéressantes : [[clé, intérêt], ...] par intérêt décroissant.
func top(n: int) -> Array:
	var out := []
	for k in _regions:
		out.append([k, interest(k)])
	out.sort_custom(func(a, b): return a[1] > b[1])
	return out.slice(0, n)


func _boredom_now(st: Dictionary) -> float:
	var dt := float(clock - int(st["t"]))
	return float(st["b"]) * exp(-maxf(dt, 0.0) / maxf(recovery_time, 1.0))


## Baisse significative de l'erreur entre la fenêtre ancienne et la fenêtre récente.
func _lp(e: PackedFloat32Array) -> float:
	var n := e.size()
	if n < 4:
		return 0.0
	var h := mini(window, n / 2)
	var a0 := n - 2 * h
	var m_old := 0.0
	var m_new := 0.0
	for i in h:
		m_old += e[a0 + i]
		m_new += e[n - h + i]
	m_old /= float(h)
	m_new /= float(h)
	var v_old := 0.0
	var v_new := 0.0
	for i in h:
		v_old += (e[a0 + i] - m_old) * (e[a0 + i] - m_old)
		v_new += (e[n - h + i] - m_new) * (e[n - h + i] - m_new)
	v_old /= float(h - 1)
	v_new /= float(h - 1)
	var se := sqrt((v_old + v_new) / float(h))
	var drop := m_old - m_new - noise_z * se
	if drop <= 0.0:
		return 0.0
	return clampf(drop / (m_old + error_floor), 0.0, 1.0)


# --- Sérialisation ----------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var regs := {}
	for k in _regions:
		var st: Dictionary = _regions[k]
		regs[k] = {"e": Array(st["e"]), "n": st["n"], "b": st["b"], "t": st["t"], "r": st["r"]}
	return {"format": FORMAT, "version": VERSION, "window": window, "progress_weight": progress_weight,
		"novelty_weight": novelty_weight, "max_reward": max_reward, "error_floor": error_floor,
		"noise_z": noise_z, "habituation_rate": habituation_rate, "recovery_time": recovery_time,
		"clock": clock, "regions": regs}


static func from_dict(d: Dictionary) -> LearningProgress:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return null
	var p := LearningProgress.new()
	p.window = maxi(int(d.get("window", p.window)), 2)
	p.progress_weight = float(d.get("progress_weight", p.progress_weight))
	p.novelty_weight = float(d.get("novelty_weight", p.novelty_weight))
	p.max_reward = float(d.get("max_reward", p.max_reward))
	p.error_floor = float(d.get("error_floor", p.error_floor))
	p.noise_z = float(d.get("noise_z", p.noise_z))
	p.habituation_rate = float(d.get("habituation_rate", p.habituation_rate))
	p.recovery_time = float(d.get("recovery_time", p.recovery_time))
	p.clock = int(d.get("clock", 0))
	var regs: Dictionary = d.get("regions", {})
	for k in regs:
		var st: Dictionary = regs[k]
		p._regions[str(k)] = {"e": PackedFloat32Array(st.get("e", [])), "n": int(st.get("n", 0)),
			"b": clampf(float(st.get("b", 0.0)), 0.0, 1.0), "t": int(st.get("t", 0)), "r": float(st.get("r", 0.0))}
	return p
