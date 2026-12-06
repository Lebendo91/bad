extends LumiTest
## Apprentissage : progrès d'apprentissage et récompense intrinsèque (LearningProgress).
## Région apprenable : progrès élevé puis nul une fois maîtrisée. Région aléatoire : aucun
## progrès malgré l'erreur (anti « reward hacking »). Récompense bornée, lassitude, rechargement.


func run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var lp := LearningProgress.new()
	check(LearningProgress.region_key("push", 3) == "push|3", "clé de région verbe|concept")
	check_near(lp.interest("inconnue"), lp.novelty_weight, 1.0e-6, "région inconnue : intérêt = nouveauté maximale")
	var lp_learn := PackedFloat32Array()
	var rw_learn := PackedFloat32Array()
	var lp_noise := PackedFloat32Array()
	var rw_noise := PackedFloat32Array()
	var bounded := true
	for t in 80:
		# Erreur d'une région qu'on apprend (décroissance) et d'une région imprévisible.
		var e_learn := 0.25 * exp(-float(t) / 12.0) + 0.01 + absf(MathX.gauss(rng, 0.0, 0.005))
		var e_noise := clampf(0.2 + MathX.gauss(rng, 0.0, 0.06), 0.0, 1.0)
		var r1 := lp.record("pousser|balle", e_learn)
		var r2 := lp.record("secouer|nuage", e_noise)
		bounded = bounded and r1 >= 0.0 and r1 <= lp.max_reward and r2 >= 0.0 and r2 <= lp.max_reward
		rw_learn.append(r1)
		lp_learn.append(lp.progress("pousser|balle"))
		rw_noise.append(r2)
		lp_noise.append(lp.progress("secouer|nuage"))
	var txt := ""
	for i in range(0, 80, 10):
		txt += "%.2f/%.2f " % [_mean(lp_learn, i, i + 10), _mean(rw_learn, i, i + 10)]
	print("  mesure : région apprenable, progrès/récompense par tranche de 10 : %s" % txt)
	check(bounded, "récompenses toujours dans [0, %.1f]" % lp.max_reward)
	var peak := _max(lp_learn, 0, 30)
	check(peak > 0.3 and _mean(lp_learn, 60, 80) < 0.05,
		"progrès élevé pendant l'apprentissage (max %.2f) puis nul une fois maîtrisé (%.3f)" % [peak, _mean(lp_learn, 60, 80)])
	check(_mean(rw_learn, 60, 80) < 0.2 * _mean(rw_learn, 5, 25),
		"récompense : %.3f pendant l'apprentissage -> %.3f maîtrisé (habituation)" % [_mean(rw_learn, 5, 25), _mean(rw_learn, 60, 80)])
	check(_max(lp_noise, 0, 80) < 0.5 * peak and _mean(lp_noise, 0, 80) < 0.03,
		"région aléatoire : pas de faux progrès (moyenne %.3f, max %.2f) malgré une erreur de %.2f" % [_mean(lp_noise, 0, 80), _max(lp_noise, 0, 80), lp.recent_error("secouer|nuage")])
	check(_mean(rw_noise, 5, 25) < 0.6 * _mean(rw_learn, 5, 25),
		"le bruit attire moins que l'apprenable (%.3f contre %.3f)" % [_mean(rw_noise, 5, 25), _mean(rw_learn, 5, 25)])
	# Lassitude : forte après des visites répétées, retombe quand la région est délaissée.
	var b_busy := lp.boredom("pousser|balle")
	for i in 600:
		lp.record("ailleurs|%d" % (i % 30), 0.05)
	var b_rest := lp.boredom("pousser|balle")
	check(b_busy > 0.6 and b_rest < 0.1, "lassitude : %.2f après 80 visites, %.2f après 600 expériences ailleurs" % [b_busy, b_rest])
	check(lp.interest("pousser|balle") < 0.1, "même reposée, une région maîtrisée reste peu intéressante (intérêt %.3f)" % lp.interest("pousser|balle"))
	# Répéter la même expérience ne rapporte presque rien (pas de « farming »).
	var farm := 0.0
	for i in 200:
		farm += lp.record("toucher|caillou", 0.02)
	check(farm < 4.0, "200 répétitions d'une expérience sans progrès : récompense cumulée %.2f seulement" % farm)
	var top: Array = lp.top(3)
	check(top.size() == 3 and float(top[0][1]) >= float(top[2][1]), "classement des régions par intérêt")
	# Rechargement : mêmes récompenses ensuite.
	var r := LearningProgress.from_dict(JSON.parse_string(JSON.stringify(lp.to_dict())))
	var same := r != null
	if r:
		for i in 20:
			var e := 0.1 * exp(-float(i) / 5.0)
			same = same and absf(lp.record("nouvelle", e) - r.record("nouvelle", e)) < 1.0e-6
	check(same, "rechargement JSON : récompenses identiques ensuite")


func _mean(a: PackedFloat32Array, from: int, to: int) -> float:
	var s := 0.0
	for i in range(from, to):
		s += a[i]
	return s / float(maxi(to - from, 1))


func _max(a: PackedFloat32Array, from: int, to: int) -> float:
	var m := 0.0
	for i in range(from, to):
		m = maxf(m, a[i])
	return m
