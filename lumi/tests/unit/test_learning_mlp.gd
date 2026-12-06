extends LumiTest
## Apprentissage : perceptron multicouche (Mlp).
## Gradient exact (différences finies), régression non linéaire apprise, vitesse d'un lot,
## déterminisme à graine fixe, rechargement JSON à l'identique.


func run() -> void:
	_test_gradient()
	_test_regression()
	_test_speed()
	_test_determinism()
	_test_serialization()


func _rand_vec(rng: RandomNumberGenerator, n: int, lo := -1.0, hi := 1.0) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	for i in n:
		v.append(rng.randf_range(lo, hi))
	return v


## Rétropropagation comparée aux différences finies (tailles non multiples de 4 : remplissage).
func _test_gradient() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var m := Mlp.new([3, 5, 6, 2], 11)
	var xs := []
	var ys := []
	for s in 4:
		xs.append(_rand_vec(rng, 3))
		ys.append(_rand_vec(rng, 2))
	var g := m.gradient(xs, ys)
	var p := m.get_params()
	check(g.size() == p.size() and p.size() == m.param_count(), "gradient : %d paramètres" % p.size())
	var h := 5.0e-3
	var worst := 0.0
	for k in p.size():
		var q := p.duplicate()
		q[k] = p[k] + h
		m.set_params(q)
		var lp := m.mse(xs, ys)
		q[k] = p[k] - h
		m.set_params(q)
		var lm := m.mse(xs, ys)
		var num := (lp - lm) / (2.0 * h)
		worst = maxf(worst, absf(num - g[k]) / (1.0e-3 + absf(num)))
	m.set_params(p)
	check(worst < 0.03, "gradient = différences finies (écart relatif max %.4f)" % worst)


## Fonction non linéaire de 4 variables : l'erreur de test doit baisser d'au moins 80 %.
func _test_regression() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var f := func(x: PackedFloat32Array) -> PackedFloat32Array:
		return PackedFloat32Array([sin(2.0 * x[0]) * cos(1.5 * x[1]), x[2] * x[2] - 0.5 * x[3] + 0.3 * x[0] * x[3]])
	var train_x := []
	var train_y := []
	for s in 256:
		var x := _rand_vec(rng, 4)
		train_x.append(x)
		train_y.append(f.call(x))
	var test_x := []
	var test_y := []
	for s in 200:
		var x := _rand_vec(rng, 4)
		test_x.append(x)
		test_y.append(f.call(x))
	var m := Mlp.new([4, 32, 32, 2], 3)
	var before := m.mse(test_x, test_y)
	var t0 := Time.get_ticks_msec()
	for step in 600:
		var xs := []
		var ys := []
		for b in 32:
			var i := rng.randi() % train_x.size()
			xs.append(train_x[i])
			ys.append(train_y[i])
		m.train_batch(xs, ys, 0.005)
	var after := m.mse(test_x, test_y)
	var red := 1.0 - after / before
	check(red >= 0.8, "régression non linéaire : erreur de test %.4f -> %.4f (−%.1f %%, 600 lots en %d ms)" % [before, after, 100.0 * red, Time.get_ticks_msec() - t0])


## Un lot de 32 exemples sur [32, 32, 32, 10] doit s'entraîner en moins de 5 ms.
func _test_speed() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var m := Mlp.new([32, 32, 32, 10], 7)
	var xs := []
	var ys := []
	for s in 32:
		xs.append(_rand_vec(rng, 32, 0.0, 1.0))
		ys.append(_rand_vec(rng, 10))
	for r in 3:
		m.train_batch(xs, ys, 0.003)
	var reps := 20
	var t0 := Time.get_ticks_usec()
	for r in reps:
		m.train_batch(xs, ys, 0.003)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / float(reps)
	t0 = Time.get_ticks_usec()
	for r in 200:
		m.forward(xs[r % 32])
	var us := float(Time.get_ticks_usec() - t0) / 200.0
	check(ms < 5.0, "vitesse : lot de 32 sur [32, 32, 32, 10] (%d paramètres) en %.2f ms ; propagation avant %.1f µs" % [m.param_count(), ms, us])
	var short := m.forward(PackedFloat32Array([0.5, 0.5]))
	check(short.size() == 10, "entrée trop courte complétée par des zéros")


func _train_copy(seed: int) -> Mlp:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var m := Mlp.new([6, 8, 3], seed)
	for step in 20:
		var xs := []
		var ys := []
		for b in 8:
			xs.append(_rand_vec(rng, 6))
			ys.append(_rand_vec(rng, 3))
		m.train_batch(xs, ys, 0.01)
	return m


func _test_determinism() -> void:
	var a := _train_copy(4).get_params()
	var b := _train_copy(4).get_params()
	var c := _train_copy(5).get_params()
	check(a == b, "même graine et mêmes données -> mêmes poids (reproductible)")
	check(a != c, "graines différentes -> poids différents")


func _test_serialization() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var m := _train_copy(4)
	var text := JSON.stringify(m.to_dict())
	var parsed: Variant = JSON.parse_string(text)
	var r := Mlp.from_dict(parsed)
	check(r != null, "rechargement depuis JSON (%d octets)" % text.length())
	if r == null:
		return
	var same := true
	for k in 20:
		var x := _rand_vec(rng, 6)
		if m.forward(x) != r.forward(x):
			same = false
	check(same, "prédictions identiques après rechargement")
	# L'état d'Adam est conservé : la suite de l'entraînement est identique.
	var xs := [_rand_vec(rng, 6), _rand_vec(rng, 6)]
	var ys := [_rand_vec(rng, 3), _rand_vec(rng, 3)]
	for k in 5:
		m.train_batch(xs, ys, 0.01)
		r.train_batch(xs, ys, 0.01)
	check(m.get_params() == r.get_params(), "entraînement poursuivi à l'identique (moments d'Adam sauvegardés)")
	var light := Mlp.from_dict(JSON.parse_string(JSON.stringify(m.to_dict(false))))
	check(light != null and light.get_params() == m.get_params() and light.steps == 0, "sauvegarde légère sans état d'Adam")
	var bad := m.to_dict()
	bad["version"] = 99
	check(Mlp.from_dict(bad) == null, "version inconnue refusée")
