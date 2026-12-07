extends LumiTest
## Apprentissage : modèle d'effets (ensemble de 3 Mlp) dans un petit monde synthétique.
##
## Comme dans WorldRules, les effets découlent de propriétés CACHÉES (masse, rigidité,
## résonance, comestibilité, goût, parfum, ancrage) : pousser un objet léger le déplace,
## toucher un objet résonant fait du son, manger un fruit nourrit... Le modèle ne voit que
## l'apparence (bruitée), le verbe et le contexte. On mesure :
## - la généralisation à de NOUVELLES instances de sortes connues ;
## - le désaccord de l'ensemble, nettement plus grand sur une sorte jamais vue ;
## - le progrès d'apprentissage, élevé pendant l'apprentissage puis retombé ;
## - l'entraînement asynchrone (fil principal libre, résultat identique au synchrone) ;
## - le rechargement JSON (prédictions identiques).

enum { MOVED, SOUND, LIGHT, SMELL, TASTE, NUTRITION, HARDNESS, TRANSFORMED, WET, ACHIEVED }
const VERBS_USED := ["look", "sniff", "touch", "push", "pick_up", "eat", "shake"]

## Sortes : apparence de base (format EntityFactory._look) + propriétés cachées.
var KINDS := {
	"balle": {"look": [Color(0.86, 0.36, 0.33), Color(0.98, 0.96, 0.9), 0.13, 1.0, 0.0, 0.0, 0.0, 0.45, 0.0, 0.0],
		"props": {"mass": 0.25, "rigid": 0.35, "resonance": 0.25, "movable": true, "taste": -0.4}},
	"caillou": {"look": [Color(0.62, 0.6, 0.58), Color(0.55, 0.53, 0.51), 0.06, 0.75, 0.15, 0.4, 0.0, 0.25, 0.0, 0.0],
		"props": {"mass": 0.35, "rigid": 1.0, "resonance": 0.4, "movable": true, "taste": -0.4}},
	"pomme": {"look": [Color(0.86, 0.36, 0.33), Color(0.55, 0.7, 0.4), 0.06, 0.95, 0.05, 0.05, 0.0, 0.6, 0.0, 0.0],
		"props": {"mass": 0.15, "rigid": 0.5, "edible": 0.35, "taste": 0.8, "fragrance": 0.35, "resonance": 0.1, "movable": true}},
	"pomme de pin": {"look": [Color(0.45, 0.32, 0.22), Color(0.65, 0.5, 0.35), 0.06, 0.5, 0.6, 0.0, 0.5, 0.0, 0.0, 0.0],
		"props": {"mass": 0.05, "rigid": 0.6, "taste": -0.6, "resonance": 0.15, "movable": true}},
	"carillon": {"look": [Color(0.98, 0.85, 0.4), Color(0.65, 0.5, 0.35), 0.3, 0.3, 0.85, 0.0, 0.0, 0.8, 1.0, 0.0],
		"props": {"rigid": 0.9, "resonance": 0.95, "taste": -0.4}},
	"buisson bleu": {"look": [Color(0.5, 0.7, 0.45), Color(0.45, 0.55, 0.85), 0.65, 0.85, 0.1, 0.2, 0.75, 0.0, 1.0, 0.0],
		"props": {"rigid": 0.3, "shakeable": true, "edible": 0.12, "taste": 0.6, "fragrance": 0.25, "resonance": 0.15}},
	"champignon rouge": {"look": [Color(0.85, 0.3, 0.28), Color(0.98, 0.97, 0.92), 0.1, 0.6, 0.2, 0.4, 0.0, 0.2, 1.0, 0.0],
		"props": {"rigid": 0.2, "edible": 0.05, "taste": -0.8, "fragrance": -0.2}},
	"marguerite": {"look": [Color(0.98, 0.98, 0.95), Color(0.98, 0.85, 0.4), 0.3, 0.5, 0.65, 0.1, 0.1, 0.05, 1.0, 0.0],
		"props": {"rigid": 0.05, "fragrance": 0.4, "taste": -0.35}},
}
## Sortes jamais vues pendant l'apprentissage.
var UNSEEN := {
	"lanterne": {"look": [Color(0.3, 0.28, 0.32), Color(1.0, 0.93, 0.6), 0.3, 0.3, 0.85, 0.0, 0.0, 0.5, 1.0, 0.9],
		"props": {"rigid": 0.9, "resonance": 0.2, "taste": -0.4}},
	"champignon lumineux": {"look": [Color(0.73, 0.83, 0.94), Color(0.96, 0.93, 0.85), 0.1, 0.6, 0.2, 0.4, 0.0, 0.3, 1.0, 0.25],
		"props": {"rigid": 0.2, "edible": 0.05, "taste": -0.3, "fragrance": 0.1}},
}


func run() -> void:
	var t0 := Time.get_ticks_msec()
	await _test_learning_and_generalization()
	print("  (expérience principale : %d ms)" % (Time.get_ticks_msec() - t0))
	await _test_async()


# --- Monde synthétique -------------------------------------------------------------------------

func _look_of(base: Array, kind: String, idx: int) -> Dictionary:
	# Variation d'instance déterministe (couleur, taille, forme).
	var rng := RandomNumberGenerator.new()
	rng.seed = MathX.seed_from(kind, idx)
	var c1: Color = base[0]
	var c2: Color = base[1]
	var j := func(v: float, sd: float) -> float: return clampf(v + MathX.gauss(rng, 0.0, sd), 0.0, 1.0)
	return {"c1": Color(j.call(c1.r, 0.03), j.call(c1.g, 0.03), j.call(c1.b, 0.03)),
		"c2": Color(j.call(c2.r, 0.03), j.call(c2.g, 0.03), j.call(c2.b, 0.03)),
		"size": float(base[2]) * exp(MathX.gauss(rng, 0.0, 0.1)), "round": j.call(base[3], 0.03),
		"elong": j.call(base[4], 0.03), "flat": j.call(base[5], 0.03), "fuzzy": j.call(base[6], 0.03),
		"shiny": j.call(base[7], 0.03), "rooted": base[8], "glow": base[9]}


## Apparence perçue : bruit de perception à chaque observation.
func _perceive(look: Dictionary, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var a := Features.appearance(look)
	for i in a.size():
		a[i] = clampf(a[i] + MathX.gauss(rng, 0.0, 0.015), 0.0, 1.0)
	return a


## Effets (10) d'un verbe sur un objet de propriétés p ; rng null = sans bruit.
func _effects(p: Dictionary, verb: String, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(10)
	v.fill(0.0)
	var nz := func(sd: float) -> float: return MathX.gauss(rng, 0.0, sd) if rng else 0.0
	var rigid := float(p.get("rigid", 0.5))
	var res := float(p.get("resonance", 0.0))
	var mass := float(p.get("mass", 1.0))
	var movable := bool(p.get("movable", false))
	match verb:
		"look":
			v[ACHIEVED] = 1.0
		"sniff":
			v[SMELL] = float(p.get("fragrance", 0.0)) + nz.call(0.04)
			v[ACHIEVED] = 1.0
		"touch":
			v[HARDNESS] = rigid + nz.call(0.03)
			v[ACHIEVED] = 1.0
			if res > 0.05:
				v[SOUND] = res * 0.92 + nz.call(0.03)
			if movable and mass < 0.4:
				v[MOVED] = clampf(0.012 / mass, 0.0, 1.0)
		"push":
			v[HARDNESS] = rigid + nz.call(0.03)
			if movable:
				var moved := clampf(0.3 / (mass + 0.1), 0.0, 1.0)
				v[MOVED] = moved + nz.call(0.03)
				v[ACHIEVED] = 1.0 if moved > 0.15 else 0.0
				if res > 0.05:
					v[SOUND] = res * clampf(0.95 / mass * 0.25, 0.2, 1.0)
			elif p.get("shakeable", false):
				v[SOUND] = 0.45 * 0.35 + nz.call(0.03)
		"pick_up":
			v[HARDNESS] = rigid + nz.call(0.03)
			if movable and mass <= 0.6:
				v[ACHIEVED] = 1.0
		"eat":
			v[HARDNESS] = rigid + nz.call(0.03)
			var edible := float(p.get("edible", 0.0))
			var taste := float(p.get("taste", -0.4))
			if rigid > 0.85:
				v[TASTE] = -0.3 + nz.call(0.03)
			elif edible <= 0.0:
				v[TASTE] = taste + nz.call(0.05)
			else:
				v[NUTRITION] = edible + nz.call(0.02)
				v[TASTE] = taste + nz.call(0.05)
				v[SMELL] = float(p.get("fragrance", 0.0)) * 0.5
				v[ACHIEVED] = 1.0
				v[TRANSFORMED] = 1.0
		"shake":
			v[HARDNESS] = rigid + nz.call(0.03)
			if p.get("shakeable", false):
				v[ACHIEVED] = 1.0
				v[SOUND] = 0.45 + nz.call(0.03)
	for i in v.size():
		var lo := -1.0 if i in [LIGHT, SMELL, TASTE] else 0.0
		v[i] = clampf(v[i], lo, 1.0)
	return v


func _context(rng: RandomNumberGenerator) -> PackedFloat32Array:
	return Features.context({"holding": rng.randf() < 0.3, "in_water": rng.randf() < 0.1,
		"near_water": rng.randf() < 0.2, "night": rng.randf() < 0.3})


## Jeu d'évaluation sans bruit : [x, y].
func _eval_set(kinds: Dictionary, instances: Array) -> Array:
	var xs := []
	var ys := []
	for k in kinds:
		for idx in instances:
			var app := Features.appearance(_look_of(kinds[k]["look"], k, idx))
			for verb in VERBS_USED:
				xs.append(Features.compose(app, verb, Features.context({})))
				ys.append(_effects(kinds[k]["props"], verb, null))
	return [xs, ys]


func _eval_mse(m: EffectModel, set: Array) -> float:
	var s := 0.0
	for i in set[0].size():
		s += m.prediction_error(set[0][i], set[1][i])
	return s / float(set[0].size())


func _mean_disagreement(m: EffectModel, set: Array) -> float:
	var s := 0.0
	for x in set[0]:
		s += float(m.predict(x)["disagreement"])
	return s / float(set[0].size())


## Expérience : un objet connu (instances 0..4), un verbe, un contexte au hasard.
func _experience(rng: RandomNumberGenerator) -> Dictionary:
	var names := KINDS.keys()
	var k: String = names[rng.randi() % names.size()]
	var idx := rng.randi() % 5
	var verb: String = VERBS_USED[rng.randi() % VERBS_USED.size()]
	var app := _perceive(_look_of(KINDS[k]["look"], k, idx), rng)
	return {"kind": k, "verb": verb, "app": app, "x": Features.compose(app, verb, _context(rng)),
		"y": _effects(KINDS[k]["props"], verb, rng)}


# --- Apprentissage, généralisation, désaccord, progrès ---------------------------------------

func _test_learning_and_generalization() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var model := EffectModel.new(17)
	var concepts := ConceptLearner.new()
	var lp := LearningProgress.new()
	lp.window = 10
	lp.habituation_rate = 0.0   # ici on isole le progrès (la lassitude est testée à part)
	var verb_early := {}
	var known := _eval_set(KINDS, [100, 101, 102, 103])
	var unseen := _eval_set(UNSEEN, [100, 101, 102, 103])
	var mse_before := _eval_mse(model, known)
	# Référence « verbe seul » : moyenne des effets par verbe sur les expériences.
	var verb_sum := {}
	var verb_n := {}
	var lp_trace := PackedFloat32Array()
	var reward_trace := PackedFloat32Array()
	var n_samples := 1500
	for t in n_samples:
		var e := _experience(rng)
		var cid: int = concepts.observe(e["app"])["concept_id"]
		var region := LearningProgress.region_key(e["verb"], cid)
		var err := model.add_sample(e["x"], e["y"], region)
		reward_trace.append(lp.record(region, err))
		lp_trace.append(lp.progress(region))
		if t == 149:
			for v in VERBS_USED:
				verb_early[v] = model.verb_error(v)
		if not verb_sum.has(e["verb"]):
			verb_sum[e["verb"]] = PackedFloat32Array()
			verb_sum[e["verb"]].resize(10)
			verb_n[e["verb"]] = 0
		for j in 10:
			verb_sum[e["verb"]][j] += e["y"][j]
		verb_n[e["verb"]] += 1
		if (t + 1) % 25 == 0:
			model.train_steps(10)
		if (t + 1) % 300 == 0:
			await process_frame   # laisse respirer la boucle principale
	var mse_after := _eval_mse(model, known)
	# Erreur de la référence « verbe seul » sur les nouvelles instances.
	var base := 0.0
	for i in known[0].size():
		var verb := Features.verb_of(known[0][i])
		var mean := PackedFloat32Array()
		for j in 10:
			mean.append(float(verb_sum[verb][j]) / float(verb_n[verb]))
		base += EffectModel.mse_of(mean, known[1][i])
	base /= float(known[0].size())
	print("  mesure : erreur sur nouvelles instances de sortes connues : avant %.4f, après %.4f ; référence « verbe seul » %.4f" % [mse_before, mse_after, base])
	check(mse_after < 0.15 * mse_before, "M3 : erreur de prédiction en baisse (%.4f -> %.4f, −%.0f %%)" % [mse_before, mse_after, 100.0 * (1.0 - mse_after / mse_before)])
	check(mse_after < 0.01, "généralisation : faible erreur sur une NOUVELLE instance d'une sorte connue (MSE %.4f, RMSE %.3f)" % [mse_after, sqrt(mse_after)])
	check(mse_after < 0.35 * base, "l'apparence sert : erreur %.4f contre %.4f en ne regardant que le verbe" % [mse_after, base])
	var hist := model.error_history()
	var early := _mean(hist, 0, 25)
	var late := _mean(hist, hist.size() - 100, hist.size())
	check(late < 0.2 * early, "surprise en ligne : erreur des 25 premières expériences (avant tout entraînement) %.4f -> 100 dernières %.4f" % [early, late])
	var dk := _mean_disagreement(model, known)
	var du := _mean_disagreement(model, unseen)
	check(du > 3.0 * dk, "désaccord de l'ensemble : sorte jamais vue %.5f contre %.5f sur sortes connues (× %.1f)" % [du, dk, du / maxf(dk, 1e-9)])
	var du_l := _mean_disagreement(model, _eval_set({"lanterne": UNSEEN["lanterne"]}, [100]))
	var du_m := _mean_disagreement(model, _eval_set({"champignon lumineux": UNSEEN["champignon lumineux"]}, [100]))
	print("  mesure : désaccord lanterne %.5f, champignon lumineux %.5f" % [du_l, du_m])
	# Erreurs suivies par verbe et par région.
	var verbs_ok := true
	var verb_txt := ""
	for v in VERBS_USED:
		verbs_ok = verbs_ok and model.verb_error(v) >= 0.0 and model.verb_error(v) < float(verb_early[v])
		verb_txt += "%s %.4f->%.4f  " % [v, float(verb_early[v]), model.verb_error(v)]
	check(verbs_ok, "erreur suivie par verbe, en baisse pour chacun : %s" % verb_txt)
	check(model.verb_error("pour") < 0.0, "verbe jamais essayé : pas d'erreur suivie")
	var some_region := LearningProgress.region_key("eat", concepts.recognize(Features.appearance(_look_of(KINDS["pomme"]["look"], "pomme", 0)))["concept_id"])
	check(model.region_count(some_region) > 5 and model.region_error(some_region) >= 0.0,
		"erreur suivie par région (%s : %d essais, erreur %.4f ; %d régions)" % [some_region, model.region_count(some_region), model.region_error(some_region), model.stats()["regions"]])
	print("  mesure : %d concepts formés pendant le flux (8 sortes) ; progrès moyen par région : %.3f (début) %.3f (fin)"
		% [concepts.size(), _mean(lp_trace, 0, 300), _mean(lp_trace, n_samples - 300, n_samples)])
	# Une sorte NOUVELLE (lanterne) : en la touchant, le progrès monte pendant l'apprentissage
	# puis retombe une fois maîtrisée ; une région déjà sue (regarder une marguerite) reste
	# sans intérêt. Lassitude par défaut (habituation) activée.
	lp.habituation_rate = LearningProgress.new().habituation_rate
	var lan: Dictionary = UNSEEN["lanterne"]
	var daisy: Dictionary = KINDS["marguerite"]
	var lp_new := PackedFloat32Array()
	var rw_new := PackedFloat32Array()
	var lp_old := PackedFloat32Array()
	var rw_old := PackedFloat32Array()
	var err_new := PackedFloat32Array()
	var new_region := ""
	for it in 80:
		var app := _perceive(_look_of(lan["look"], "lanterne", rng.randi() % 5), rng)
		new_region = LearningProgress.region_key("touch", concepts.observe(app)["concept_id"])
		var err := model.add_sample(Features.compose(app, "touch", _context(rng)), _effects(lan["props"], "touch", rng), new_region)
		err_new.append(err)
		rw_new.append(lp.record(new_region, err))
		lp_new.append(lp.progress(new_region))
		var app2 := _perceive(_look_of(daisy["look"], "marguerite", rng.randi() % 5), rng)
		var old_region := LearningProgress.region_key("look", concepts.observe(app2)["concept_id"])
		var err2 := model.add_sample(Features.compose(app2, "look", _context(rng)), _effects(daisy["props"], "look", rng), old_region)
		rw_old.append(lp.record(old_region, err2))
		lp_old.append(lp.progress(old_region))
		var e := _experience(rng)   # le reste du monde continue d'être pratiqué
		model.add_sample(e["x"], e["y"])
		model.train_steps(4)
	var txt := ""
	for i in range(0, 80, 10):
		txt += "%.2f/%.3f " % [_mean(lp_new, i, i + 10), _mean(err_new, i, i + 10)]
	print("  mesure : lanterne touchée, progrès/erreur par tranche de 10 essais : %s" % txt)
	var lp_learning := _mean(lp_new, 5, 30)
	var lp_mastered := _mean(lp_new, 60, 80)
	check(lp_learning > 0.05 and lp_learning > 5.0 * _mean(lp_old, 0, 80) and lp_mastered < 0.25 * lp_learning,
		"progrès d'apprentissage élevé pendant l'apprentissage d'une sorte nouvelle (%.2f, contre %.3f pour une région sue) puis retombé une fois maîtrisée (%.2f)" % [lp_learning, _mean(lp_old, 0, 80), lp_mastered])
	check(_mean(rw_new, 60, 80) < 0.3 * _mean(rw_new, 0, 30),
		"récompense intrinsèque : %.3f en apprenant -> %.3f une fois maîtrisé (habituation)" % [_mean(rw_new, 0, 30), _mean(rw_new, 60, 80)])
	check(_mean(lp_old, 0, 80) < 0.05 and _mean(rw_old, 0, 30) < 0.5 * _mean(rw_new, 0, 30),
		"région déjà maîtrisée : progrès %.3f, récompense %.3f (contre %.3f pour la nouveauté)" % [_mean(lp_old, 0, 80), _mean(rw_old, 0, 30), _mean(rw_new, 0, 30)])
	# Rechargement : prédictions identiques, suivi conservé, suite identique.
	var text := JSON.stringify(model.to_dict())
	var r := EffectModel.from_dict(JSON.parse_string(text))
	check(r != null, "rechargement du modèle depuis JSON (%d Ko, tampon compris)" % (text.length() / 1024))
	if r:
		var same := true
		for i in 30:
			var a: Dictionary = model.predict(known[0][i])
			var b: Dictionary = r.predict(known[0][i])
			same = same and a["mean"] == b["mean"] and a["disagreement"] == b["disagreement"]
		check(same, "prédictions identiques après rechargement")
		check(absf(r.verb_error("eat") - model.verb_error("eat")) < 1.0e-9 and r.buffer.size() == model.buffer.size()
			and r.error_history() == model.error_history(), "suivi des erreurs et tampon conservés")
		model.train_steps(3)
		r.train_steps(3)
		check(model.predict(known[0][5])["mean"] == r.predict(known[0][5])["mean"], "entraînement poursuivi à l'identique après rechargement")


func _mean(a: PackedFloat32Array, from: int, to: int) -> float:
	var s := 0.0
	for i in range(from, to):
		s += a[i]
	return s / float(maxi(to - from, 1))


# --- Entraînement asynchrone -------------------------------------------------------------------

func _test_async() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var a := EffectModel.new(5)
	var b := EffectModel.new(5)
	var probes := []
	for i in 400:
		var e := _experience(rng)
		a.add_sample(e["x"], e["y"])
		b.add_sample(e["x"], e["y"])
		if i < 10:
			probes.append(e["x"])
	var steps := 40
	var t0 := Time.get_ticks_usec()
	a.train_steps(steps)
	var sync_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	var t_launch := Time.get_ticks_usec()
	var started := b.train_async(steps)
	var launch_ms := float(Time.get_ticks_usec() - t_launch) / 1000.0
	check(started and b.is_training() and not b.train_async(5), "train_async lancé (un seul entraînement à la fois)")
	var frames := 0
	var max_main := launch_ms
	var sum_main := 0.0
	var max_gap := 0.0
	var last := Time.get_ticks_usec()
	var t_start := last
	var swapped := false
	while not swapped and Time.get_ticks_usec() - t_start < 30_000_000:
		await process_frame
		var now := Time.get_ticks_usec()
		max_gap = maxf(max_gap, float(now - last) / 1000.0)
		# Travail typique du fil principal pendant l'entraînement : prédire, ranger une expérience.
		var w0 := Time.get_ticks_usec()
		swapped = b.poll()
		var e := _experience(rng)
		for k in 3:
			b.predict(e["x"])
		b.add_sample(e["x"], e["y"])
		var main_ms := float(Time.get_ticks_usec() - w0) / 1000.0
		max_main = maxf(max_main, main_ms)
		sum_main += main_ms
		frames += 1
		last = Time.get_ticks_usec()
	var wall_ms := float(Time.get_ticks_usec() - t_start) / 1000.0
	check(swapped and not b.is_training(), "poids échangés dans le fil principal après %d images (%.0f ms ; le même entraînement synchrone : %.0f ms)" % [frames, wall_ms, sync_ms])
	check(frames >= 10, "la boucle principale a continué pendant l'entraînement (%d images)" % frames)
	# Une image bloquée par l'entraînement durerait autant que l'entraînement synchrone ; un seuil à
	# 10 % de celui-ci (au moins 4 ms) tolère la préemption par l'OS quand la machine est chargée.
	check(max_main < maxf(4.0, sync_ms * 0.1) and sum_main / maxf(frames, 1) < 2.0, "temps du fil principal par image pendant l'entraînement : max %.2f ms (seuil %.1f), moyenne %.2f ms (lancement %.2f ms)" % [max_main, maxf(4.0, sync_ms * 0.1), sum_main / maxf(frames, 1), launch_ms])
	check(max_gap < 16.7, "aucune image bloquée : intervalle max entre images %.2f ms" % max_gap)
	var same := true
	for x in probes:
		same = same and a.predict(x)["mean"] == b.predict(x)["mean"]
	check(same and a.trained_steps == b.trained_steps, "asynchrone = synchrone : mêmes poids après %d pas (graine fixe)" % steps)
	# Annulation et attente bloquante (fermeture).
	check(b.train_async(200), "nouvel entraînement lancé")
	b.cancel()
	b.wait()
	check(not b.is_training() and b.trained_steps < steps + 200, "annulation : arrêt anticipé (%d pas au total)" % b.trained_steps)
