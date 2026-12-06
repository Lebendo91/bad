class_name QLearner
extends RefCounted
## Valeur des options par Q-learning semi-markovien (SMDP) à approximation linéaire.
##
##   Q(s, o) = w_o · φ(s) + b_o        (φ : caractéristiques d'état de dimension fixée par l'appelant)
## Mise à jour après une option o lancée en s, qui a duré τ et rapporté r (cumulée, déjà
## actualisée par l'appelant si besoin), pour arriver en s' :
##   δ = r + γ^τ · max_o' Q(s', o') − Q(s, o)      (sans le terme max si l'état est terminal)
##   w_o += α · δ · φ(s) / (1 + |φ(s)|²)           (pas normalisé : indépendant de l'échelle de φ)
## Avec lambda_ > 0 : traces d'éligibilité (Watkins), atténuées de γ^τ·λ entre deux décisions
## et effacées après une option non gloutonne.
## Les options sont des chaînes créées à la volée (valeur initiale initial_value).

const VERSION := 1
const FORMAT := "lumi.q_learner"

var feature_dim := 8
var alpha := 0.2
var gamma := 0.95               ## actualisation par unité de durée τ (choisie par l'appelant)
var lambda_ := 0.0
var initial_value := 0.0
var updates := 0

var _w := {}                    ## option -> PackedFloat32Array (feature_dim + 1 : biais en dernier)
var _e := {}                    ## option -> traces d'éligibilité (même forme)
var _trace_decay := 0.0         ## γ^τ·λ de la dernière transition
var _last_next_options: Array = []


func _init(p_feature_dim := 8, p_alpha := 0.2, p_gamma := 0.95, p_lambda := 0.0) -> void:
	feature_dim = p_feature_dim
	alpha = p_alpha
	gamma = p_gamma
	lambda_ = p_lambda


func ensure_option(option: String) -> void:
	if not _w.has(option):
		var w := PackedFloat32Array()
		w.resize(feature_dim + 1)
		w.fill(0.0)
		w[feature_dim] = initial_value
		_w[option] = w


func has_option(option: String) -> bool:
	return _w.has(option)


func options() -> Array:
	var o := _w.keys()
	o.sort()
	return o


func value(phi: PackedFloat32Array, option: String) -> float:
	if not _w.has(option):
		return initial_value
	var w: PackedFloat32Array = _w[option]
	var s := w[feature_dim]
	for i in mini(feature_dim, phi.size()):
		s += w[i] * phi[i]
	return s


## Valeurs Q des options (toutes les options connues si la liste est vide) : pour expliquer.
func values(phi: PackedFloat32Array, opts: Array = []) -> Dictionary:
	var out := {}
	for o in (opts if not opts.is_empty() else options()):
		out[o] = value(phi, o)
	return out


## Option de plus grande valeur ("" si aucune).
func best(phi: PackedFloat32Array, opts: Array = []) -> String:
	var b := ""
	var bv := -INF
	for o in (opts if not opts.is_empty() else options()):
		var v := value(phi, o)
		if v > bv:
			bv = v
			b = o
	return b


func max_value(phi: PackedFloat32Array, opts: Array = []) -> float:
	var list: Array = opts if not opts.is_empty() else options()
	if list.is_empty():
		return initial_value
	var bv := -INF
	for o in list:
		bv = maxf(bv, value(phi, o))
	return bv


## Probabilités softmax de choix (température > 0 fournie par l'appelant, ex. selon l'humeur).
func probabilities(phi: PackedFloat32Array, opts: Array, temperature: float) -> Dictionary:
	var scores := PackedFloat32Array()
	for o in opts:
		scores.append(value(phi, o))
	var p := MathX.softmax_probs(scores, temperature)
	var out := {}
	for i in opts.size():
		out[opts[i]] = p[i]
	return out


## Choix softmax parmi les options candidates.
func select(phi: PackedFloat32Array, opts: Array, temperature: float, rng: RandomNumberGenerator) -> String:
	if opts.is_empty():
		return ""
	var scores := PackedFloat32Array()
	for o in opts:
		scores.append(value(phi, o))
	return opts[MathX.softmax_pick(scores, temperature, rng)]


## Mise à jour SMDP après l'option `option` lancée en phi, d'une durée tau, de récompense
## reward, arrivée en phi_next. next_options : options possibles en phi_next (vide = toutes).
## Renvoie l'erreur temporelle δ.
func update(phi: PackedFloat32Array, option: String, reward: float, tau: float,
		phi_next: PackedFloat32Array, next_options: Array = [], terminal := false) -> float:
	ensure_option(option)
	var discount := pow(gamma, maxf(tau, 0.0))
	var target := reward
	if not terminal:
		target += discount * max_value(phi_next, next_options)
	var delta := target - value(phi, option)
	var norm := 1.0
	for i in mini(feature_dim, phi.size()):
		norm += phi[i] * phi[i]
	var step := alpha / norm
	if lambda_ <= 0.0:
		_apply(_w[option], phi, step * delta)
	else:
		# Watkins : une option non gloutonne coupe les traces.
		var greedy := best(phi, _last_next_options) == option
		for o in _e:
			var e: PackedFloat32Array = _e[o]
			for i in e.size():
				e[i] = e[i] * _trace_decay if greedy else 0.0
		if not _e.has(option):
			var z := PackedFloat32Array()
			z.resize(feature_dim + 1)
			z.fill(0.0)
			_e[option] = z
		_apply(_e[option], phi, 1.0)
		for o in _e:
			ensure_option(o)
			var w: PackedFloat32Array = _w[o]
			var e2: PackedFloat32Array = _e[o]
			for i in w.size():
				w[i] += step * delta * e2[i]
		_trace_decay = discount * lambda_
		_last_next_options = next_options.duplicate()
		if terminal:
			reset_traces()
	updates += 1
	return delta


## w += k · [φ, 1]
func _apply(w: PackedFloat32Array, phi: PackedFloat32Array, k: float) -> void:
	for i in mini(feature_dim, phi.size()):
		w[i] += k * phi[i]
	w[feature_dim] += k


func reset_traces() -> void:
	_e.clear()
	_trace_decay = 0.0
	_last_next_options = []


# --- Sérialisation ----------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var ws := {}
	for o in _w:
		ws[o] = Array(_w[o])
	return {"format": FORMAT, "version": VERSION, "feature_dim": feature_dim, "alpha": alpha,
		"gamma": gamma, "lambda": lambda_, "initial_value": initial_value, "updates": updates,
		"weights": ws}


static func from_dict(d: Dictionary) -> QLearner:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return null
	var q := QLearner.new(int(d.get("feature_dim", 8)), float(d.get("alpha", 0.2)),
			float(d.get("gamma", 0.95)), float(d.get("lambda", 0.0)))
	q.initial_value = float(d.get("initial_value", 0.0))
	q.updates = int(d.get("updates", 0))
	var ws: Dictionary = d.get("weights", {})
	for o in ws:
		var w := PackedFloat32Array(ws[o])
		if w.size() != q.feature_dim + 1:
			return null
		q._w[str(o)] = w
	return q
