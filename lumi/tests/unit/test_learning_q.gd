extends LumiTest
## Apprentissage : valeur des options (QLearner, SMDP linéaire) sur un petit SMDP jouet.
##
## État A : « rapide » (r = 0,6, τ = 1, -> A), « lent » (r = 1, τ = 6, -> A),
##          « promener » (r = 0,1, τ = 3, -> B)
## État B : « manger » (r = 1, τ = 2, -> A), « jouer » (r = 0,3, τ = 1, -> B),
##          « attendre » (r = 0, τ = 1, -> B)
## Avec γ = 0,9 : Q*(A) = rapide 6,00 > lent 4,19 > promener 4,37 ; Q*(B) = manger 5,86 > jouer 5,57.
## « lent » a la plus forte récompense immédiate mais dure longtemps : seul un apprentissage
## qui actualise par γ^τ (SMDP) le classe correctement ; en ignorant τ on le croit meilleur.

const GAMMA := 0.9
const OPTIONS := {
	0: {"rapide": [0.6, 1.0, 0], "lent": [1.0, 6.0, 0], "promener": [0.1, 3.0, 1]},
	1: {"manger": [1.0, 2.0, 0], "jouer": [0.3, 1.0, 1], "attendre": [0.0, 1.0, 1]},
}


func run() -> void:
	var qstar := _value_iteration()
	print("  mesure : Q* = %s" % str(qstar))
	var q := QLearner.new(2, 0.2, GAMMA)
	var phi_a := _phi(0)
	check(q.values(phi_a, ["rapide", "lent"]) == {"rapide": 0.0, "lent": 0.0}, "options créées à la volée (valeur initiale 0)")
	_train(q, 6000, 1, false)
	_report(q, qstar, "SMDP (γ^τ)")
	check(q.best(_phi(0), OPTIONS[0].keys()) == "rapide" and q.best(_phi(1), OPTIONS[1].keys()) == "manger",
		"après entraînement : choisit la meilleure option dans chaque état (rapide, manger)")
	var worst := 0.0
	for s in OPTIONS:
		for o in OPTIONS[s]:
			worst = maxf(worst, absf(q.value(_phi(s), o) - float(qstar[s][o])))
	check(worst < 0.4, "valeurs proches de Q* (écart max %.2f)" % worst)
	# Choix softmax : température basse = exploitation, haute = variété.
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var cold := 0
	var hot := 0
	for i in 1000:
		if q.select(_phi(0), OPTIONS[0].keys(), 0.1, rng) == "rapide":
			cold += 1
		if q.select(_phi(0), OPTIONS[0].keys(), 5.0, rng) == "rapide":
			hot += 1
	check(cold > 950 and hot < 500, "softmax : « rapide » choisi %d/1000 à T = 0,1 et %d/1000 à T = 5" % [cold, hot])
	var probs := q.probabilities(_phi(1), OPTIONS[1].keys(), 0.2)
	check(float(probs["manger"]) > float(probs["jouer"]) and absf(float(probs["manger"]) + float(probs["jouer"]) + float(probs["attendre"]) - 1.0) < 1.0e-5,
		"probabilités de choix (explication) : manger %.2f, jouer %.2f" % [float(probs["manger"]), float(probs["jouer"])])
	# Sans actualisation par la durée, l'option longue paraît meilleure : le SMDP compte.
	var naive := QLearner.new(2, 0.2, GAMMA)
	_train(naive, 6000, 1, true)
	check(naive.best(_phi(0), OPTIONS[0].keys()) == "lent", "contrôle : en ignorant τ on choisirait « lent » (%.2f contre %.2f)" % [naive.value(_phi(0), "lent"), naive.value(_phi(0), "rapide")])
	# Traces d'éligibilité : même politique.
	var ql := QLearner.new(2, 0.2, GAMMA, 0.6)
	_train(ql, 6000, 2, false)
	check(ql.best(_phi(0), OPTIONS[0].keys()) == "rapide" and ql.best(_phi(1), OPTIONS[1].keys()) == "manger", "avec traces (λ = 0,6) : même politique optimale")
	# Rechargement.
	var r := QLearner.from_dict(JSON.parse_string(JSON.stringify(q.to_dict())))
	var same := r != null
	if r:
		for s in OPTIONS:
			for o in OPTIONS[s]:
				same = same and absf(r.value(_phi(s), o) - q.value(_phi(s), o)) < 1.0e-6
	check(same, "rechargement JSON : mêmes valeurs")


func _phi(s: int) -> PackedFloat32Array:
	return PackedFloat32Array([1.0, 0.0]) if s == 0 else PackedFloat32Array([0.0, 1.0])


## Exploration uniforme (Q-learning hors politique), récompenses bruitées.
func _train(q: QLearner, n: int, seed: int, ignore_tau: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var s := 0
	for i in n:
		var opts: Array = OPTIONS[s].keys()
		var o: String = opts[rng.randi() % opts.size()]
		var spec: Array = OPTIONS[s][o]
		var r := float(spec[0]) + MathX.gauss(rng, 0.0, 0.1)
		var s2: int = spec[2]
		q.update(_phi(s), o, r, 1.0 if ignore_tau else float(spec[1]), _phi(s2), OPTIONS[s2].keys())
		s = s2


func _value_iteration() -> Dictionary:
	var v := {0: 0.0, 1: 0.0}
	var qv := {}
	for it in 500:
		qv = {}
		for s in OPTIONS:
			qv[s] = {}
			for o in OPTIONS[s]:
				var spec: Array = OPTIONS[s][o]
				qv[s][o] = float(spec[0]) + pow(GAMMA, float(spec[1])) * float(v[int(spec[2])])
			var m := -INF
			for o in qv[s]:
				m = maxf(m, float(qv[s][o]))
			v[s] = m
	return qv


func _report(q: QLearner, qstar: Dictionary, label: String) -> void:
	var txt := ""
	for s in OPTIONS:
		for o in OPTIONS[s]:
			txt += "%s %.2f (Q* %.2f)  " % [o, q.value(_phi(s), o), float(qstar[s][o])]
	print("  mesure : %s : %s" % [label, txt])
