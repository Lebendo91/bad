class_name JumpSkill
extends RefCounted
## Compétence motrice « sauter sur » : politique gaussienne contextuelle apprise par
## régression pondérée par la récompense (RWR, Peters & Schaal 2007).
##
## Contexte c = (dx, dy) : distance horizontale jusqu'au bord proche de la cible, dénivelé.
## Action a = (power, lift) ∈ [0, 1]² : vitesse horizontale et verticale à l'impulsion.
## Politique : a ~ N(μ(c), σ²·I) bornée à [0, 1]², avec μ(c) = W·ψ(c),
##   ψ(c) = [1, dx, dy, dx², dy², dx·dy]   (W : 2 × 6)
## σ décroît avec l'expérience (nombre de réussites) : on explore beaucoup au début.
## Après chaque essai, W est recalculé par moindres carrés pondérés + ridge (vers l'ancien W)
## sur les essais récents, avec les poids exp(β·(r − reward_ref)) : les réussites dominent,
## et parmi elles les sauts les plus économes ; sans aucune réussite, W ne bouge presque pas.
##
## Physique EXACTE du saut (le corps de Lumi l'implémente à l'identique) :
##   v_h = 0,6 + 2,6·power, v_y = 1,6 + 2,6·lift, g = 9,8, décollage au niveau du sol.

const VERSION := 1
const FORMAT := "lumi.jump_skill"
const FEATURES := 6
const V_H_BASE := 0.6
const V_H_GAIN := 2.6
const V_Y_BASE := 1.6
const V_Y_GAIN := 2.6
const GRAVITY := 9.8

var W := PackedFloat32Array()   ## 2 × 6, ligne 0 = power, ligne 1 = lift
var sigma_start := 0.22
var sigma_min := 0.03
var sigma_decay := 20.0         ## réussites pour diviser l'excès d'exploration par e
var beta := 8.0                 ## sélectivité des poids de la régression
var reward_ref := 1.0           ## récompense d'une réussite (référence des poids)
var ridge := 0.3
var window := 120               ## essais récents utilisés par la régression
var max_history := 240
var n_trials := 0
var n_success := 0
var _trials: Array = []         ## [dx, dy, power, lift, reward, success (0/1)]


func _init() -> void:
	W.resize(2 * FEATURES)
	W.fill(0.0)
	W[0] = 0.5                  # au départ : saut « moyen » quel que soit le contexte
	W[FEATURES] = 0.5


static func psi(c: Vector2) -> PackedFloat32Array:
	return PackedFloat32Array([1.0, c.x, c.y, c.x * c.x, c.y * c.y, c.x * c.y])


## Action moyenne (sans exploration) pour un contexte : sert aussi à évaluer la compétence.
func mean_action(c: Vector2) -> Vector2:
	var p := psi(c)
	var a := Vector2.ZERO
	for k in FEATURES:
		a.x += W[k] * p[k]
		a.y += W[FEATURES + k] * p[k]
	return a.clamp(Vector2.ZERO, Vector2.ONE)


func sigma() -> float:
	return sigma_min + (sigma_start - sigma_min) * exp(-float(n_success) / sigma_decay)


## Propose une action à essayer (exploration gaussienne autour de μ(c)).
func propose(c: Vector2, rng: RandomNumberGenerator) -> Vector2:
	var m := mean_action(c)
	var s := sigma()
	return Vector2(clampf(MathX.gauss(rng, m.x, s), 0.0, 1.0), clampf(MathX.gauss(rng, m.y, s), 0.0, 1.0))


## Enregistre le résultat d'un essai et améliore la politique.
func record(c: Vector2, a: Vector2, reward: float, success: bool) -> void:
	_trials.append([c.x, c.y, clampf(a.x, 0.0, 1.0), clampf(a.y, 0.0, 1.0), reward, 1 if success else 0])
	if _trials.size() > max_history:
		_trials = _trials.slice(_trials.size() - max_history)
	n_trials += 1
	if success:
		n_success += 1
	update_policy()


## Taux de réussite des `last` derniers essais (0 si aucun).
func success_rate(last := 15) -> float:
	var n := mini(last, _trials.size())
	if n == 0:
		return 0.0
	var s := 0
	for i in range(_trials.size() - n, _trials.size()):
		s += int(_trials[i][5])
	return float(s) / float(n)


func trial_count() -> int:
	return n_trials


## Régression pondérée par la récompense : moindres carrés pondérés + ridge vers l'ancien W.
func update_policy() -> void:
	var n := mini(window, _trials.size())
	if n == 0:
		return
	var A := PackedFloat64Array()   # 6 × 6
	A.resize(FEATURES * FEATURES)
	A.fill(0.0)
	var bp := PackedFloat64Array()
	var bl := PackedFloat64Array()
	bp.resize(FEATURES)
	bl.resize(FEATURES)
	bp.fill(0.0)
	bl.fill(0.0)
	for t in range(_trials.size() - n, _trials.size()):
		var tr: Array = _trials[t]
		var w := exp(beta * minf(float(tr[4]) - reward_ref, 0.0))
		if w < 1.0e-6:
			continue
		var p := psi(Vector2(tr[0], tr[1]))
		for i in FEATURES:
			var wpi := w * p[i]
			bp[i] += wpi * float(tr[2])
			bl[i] += wpi * float(tr[3])
			for j in FEATURES:
				A[i * FEATURES + j] += wpi * p[j]
	for i in FEATURES:
		A[i * FEATURES + i] += ridge
		bp[i] += ridge * W[i]
		bl[i] += ridge * W[FEATURES + i]
	var sp := JumpSkill.solve(A, bp, FEATURES)
	var sl := JumpSkill.solve(A, bl, FEATURES)
	if sp.size() == FEATURES and sl.size() == FEATURES:
		for i in FEATURES:
			W[i] = sp[i]
			W[FEATURES + i] = sl[i]


## Résout A·x = b (n × n, élimination de Gauss à pivot partiel). Vide si singulier.
static func solve(A_in: PackedFloat64Array, b_in: PackedFloat64Array, n: int) -> PackedFloat64Array:
	var A := A_in.duplicate()
	var b := b_in.duplicate()
	for col in n:
		var piv := col
		for r in range(col + 1, n):
			if absf(A[r * n + col]) > absf(A[piv * n + col]):
				piv = r
		if absf(A[piv * n + col]) < 1.0e-12:
			return PackedFloat64Array()
		if piv != col:
			for k in n:
				var tmp := A[col * n + k]
				A[col * n + k] = A[piv * n + k]
				A[piv * n + k] = tmp
			var tb := b[col]
			b[col] = b[piv]
			b[piv] = tb
		for r in range(col + 1, n):
			var f := A[r * n + col] / A[col * n + col]
			if f == 0.0:
				continue
			for k in range(col, n):
				A[r * n + k] -= f * A[col * n + k]
			b[r] -= f * b[col]
	var x := PackedFloat64Array()
	x.resize(n)
	for r in range(n - 1, -1, -1):
		var s := b[r]
		for k in range(r + 1, n):
			s -= A[r * n + k] * x[k]
		x[r] = s / A[r * n + r]
	return x


# --- Physique du saut (exacte, partagée avec le corps et les tests) -----------------------

## (v_h, v_y) au décollage pour une action (power, lift).
static func velocities(a: Vector2) -> Vector2:
	return Vector2(V_H_BASE + V_H_GAIN * clampf(a.x, 0.0, 1.0), V_Y_BASE + V_Y_GAIN * clampf(a.y, 0.0, 1.0))


## Saut vers une plateforme de dessus horizontal à la hauteur dy, bord proche à dx, rayon radius.
## {success, cleared (bord franchi), x_land (abscisse d'atterrissage), overshoot (m au-delà du
##  bord lointain), short (m de hauteur manquante au passage du bord), apex}
static func simulate(c: Vector2, a: Vector2, radius := 0.3) -> Dictionary:
	var v := velocities(a)
	var dx := maxf(c.x, 0.0)
	var dy := maxf(c.y, 0.0)
	var far := dx + 2.0 * radius
	var g := GRAVITY
	var te := dx / v.x
	var ye := v.y * te - 0.5 * g * te * te
	var out := {"success": false, "cleared": ye >= dy, "x_land": 0.0, "overshoot": 0.0,
		"short": maxf(dy - ye, 0.0), "apex": v.y * v.y / (2.0 * g)}
	if ye >= dy:
		var tl := (v.y + sqrt(maxf(v.y * v.y - 2.0 * g * dy, 0.0))) / g
		var xl := v.x * tl
		out["x_land"] = xl
		out["overshoot"] = maxf(xl - far, 0.0)
		out["success"] = xl <= far
	else:
		# Retombe avant le bord ou heurte le côté de la plateforme.
		out["x_land"] = minf(v.x * 2.0 * v.y / g, dx)
	return out


# --- Sérialisation ----------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"format": FORMAT, "version": VERSION, "W": Array(W), "sigma_start": sigma_start,
		"sigma_min": sigma_min, "sigma_decay": sigma_decay, "beta": beta, "reward_ref": reward_ref,
		"ridge": ridge, "window": window, "max_history": max_history, "n_trials": n_trials,
		"n_success": n_success, "trials": _trials.duplicate(true)}


static func from_dict(d: Dictionary) -> JumpSkill:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return null
	var j := JumpSkill.new()
	var w: Array = d.get("W", [])
	if w.size() != 2 * FEATURES:
		return null
	for i in w.size():
		j.W[i] = float(w[i])
	j.sigma_start = float(d.get("sigma_start", j.sigma_start))
	j.sigma_min = float(d.get("sigma_min", j.sigma_min))
	j.sigma_decay = float(d.get("sigma_decay", j.sigma_decay))
	j.beta = float(d.get("beta", j.beta))
	j.reward_ref = float(d.get("reward_ref", j.reward_ref))
	j.ridge = float(d.get("ridge", j.ridge))
	j.window = int(d.get("window", j.window))
	j.max_history = int(d.get("max_history", j.max_history))
	j.n_trials = int(d.get("n_trials", 0))
	j.n_success = int(d.get("n_success", 0))
	for t in d.get("trials", []):
		if t is Array and t.size() == 6:
			j._trials.append([float(t[0]), float(t[1]), float(t[2]), float(t[3]), float(t[4]), int(t[5])])
	return j
