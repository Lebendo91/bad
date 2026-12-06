extends LumiTest
## Apprentissage : compétence « sauter sur » (JumpSkill) avec la physique exacte du saut de Lumi.
## Environnement synthétique : plateforme de hauteur dy (0–0,6 m), bord proche à dx (0,3–1,5 m),
## rayon 0,3 ; récompense = réussite − petit coût d'énergie − pénalité de dépassement.


func run() -> void:
	_test_physics()
	_test_learning()


func _reward(res: Dictionary, a: Vector2) -> float:
	return (1.0 if res["success"] else 0.0) - 0.05 * (a.x * a.x + a.y * a.y) - 0.5 * minf(float(res["overshoot"]), 1.0)


func _test_physics() -> void:
	var v := JumpSkill.velocities(Vector2(0.5, 1.0))
	check(is_equal_approx(v.x, 1.9) and is_equal_approx(v.y, 4.2), "v_h = 0,6 + 2,6·power, v_y = 1,6 + 2,6·lift")
	var flat := JumpSkill.simulate(Vector2(0.1, 0.0), Vector2.ZERO)
	check_near(float(flat["x_land"]), 0.6 * 2.0 * 1.6 / 9.8, 1.0e-4, "saut minimal au sol : portée v_h·2v_y/g")
	check(flat["success"], "cible plate proche atteinte avec le saut minimal")
	check(not JumpSkill.simulate(Vector2(0.5, 0.3), Vector2(0.5, 0.0))["success"], "trop bas (sommet 0,13 m) : échec contre le bord")
	var over := JumpSkill.simulate(Vector2(0.3, 0.0), Vector2(1.0, 1.0))
	check(not over["success"] and float(over["overshoot"]) > 0.5, "trop fort : dépassement de %.2f m" % float(over["overshoot"]))
	# Le contexte le plus difficile reste faisable avec des actions dans [0, 1]².
	check(JumpSkill.simulate(Vector2(1.5, 0.6), Vector2(0.8, 1.0))["success"], "contexte extrême (1,5 m ; 0,6 m) faisable")


## Apprentissage sur des contextes variés : 15 premiers essais contre 15 derniers.
func _run(seed: int, n: int) -> Dictionary:
	var js := JumpSkill.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var succ := PackedInt32Array()
	for t in n:
		var c := Vector2(rng.randf_range(0.3, 1.5), rng.randf_range(0.0, 0.6))
		var a := js.propose(c, rng)
		var res := JumpSkill.simulate(c, a)
		js.record(c, a, _reward(res, a), res["success"])
		succ.append(1 if res["success"] else 0)
	return {"skill": js, "succ": succ}


func _rate(s: PackedInt32Array, from: int, to: int) -> float:
	var k := 0
	for i in range(from, to):
		k += s[i]
	return float(k) / float(to - from)


func _test_learning() -> void:
	var n := 100
	var seeds := 10
	var first := 0.0
	var last := 0.0
	var first10 := 0.0
	var last10 := 0.0
	var grid_total := 0.0
	var line := ""
	var t0 := Time.get_ticks_msec()
	var keep: JumpSkill = null
	for s in seeds:
		var r := _run(1000 + s, n)
		var succ: PackedInt32Array = r["succ"]
		first += _rate(succ, 0, 15)
		last += _rate(succ, n - 15, n)
		first10 += _rate(succ, 0, 10)
		last10 += _rate(succ, n - 10, n)
		grid_total += _grid(r["skill"])
		line += "%d/%d " % [roundi(_rate(succ, 0, 15) * 15.0), roundi(_rate(succ, n - 15, n) * 15.0)]
		if s == 0:
			keep = r["skill"]
	first /= seeds
	last /= seeds
	print("  mesure : réussites (15 premiers / 15 derniers) par graine : %s(%d ms)" % [line, Time.get_ticks_msec() - t0])
	check(first < 0.3 and last > 0.7, "M5 : réussite %.0f %% sur les 15 premiers essais -> %.0f %% sur les 15 derniers (moyenne de %d apprentissages de %d essais)" % [100.0 * first, 100.0 * last, seeds, n])
	print("  mesure : 10 premiers / 10 derniers : %.0f %% -> %.0f %%" % [100.0 * first10 / seeds, 100.0 * last10 / seeds])
	check(grid_total / seeds > 0.75, "généralisation : action moyenne réussie sur %.0f %% d'une grille de 49 contextes nouveaux" % (100.0 * grid_total / seeds))
	check(keep.sigma() < 0.5 * keep.sigma_start, "exploration réduite avec l'expérience (σ %.3f -> %.3f)" % [keep.sigma_start, keep.sigma()])
	check(keep.success_rate(15) > 0.5 and keep.trial_count() == n, "success_rate(15) = %.2f après %d essais" % [keep.success_rate(15), keep.trial_count()])
	var r := JumpSkill.from_dict(JSON.parse_string(JSON.stringify(keep.to_dict())))
	var same := r != null
	if r:
		for i in 10:
			var c := Vector2(0.3 + 0.12 * i, 0.06 * i)
			same = same and r.mean_action(c).is_equal_approx(keep.mean_action(c))
		same = same and is_equal_approx(r.success_rate(15), keep.success_rate(15)) and is_equal_approx(r.sigma(), keep.sigma())
	check(same, "rechargement JSON : même politique, même historique")


func _grid(js: JumpSkill) -> float:
	var ok := 0
	for i in 7:
		for j in 7:
			var c := Vector2(0.35 + 1.1 * i / 6.0, 0.05 + 0.5 * j / 6.0)
			if JumpSkill.simulate(c, js.mean_action(c))["success"]:
				ok += 1
	return float(ok) / 49.0
