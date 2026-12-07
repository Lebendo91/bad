class_name OfflineSim
extends RefCounted
## Vie hors ligne simulée (contrat §7, ADR 0006) : ce qui s'est passé pendant que
## l'application était fermée, de façon légère et DÉTERMINISTE (graine tirée de la sauvegarde).
##
## Pas de 10 min de temps du monde : besoins (taux de Needs), sommeil la nuit
## (SimClock.phase_at / daylight_at), siestes si l'énergie est au plus bas, repas aux sources de
## nourriture que Lumi CONNAÎT (apprises en goûtant) et réellement consommées dans le monde,
## repousse (world.update_world), émotions qui reviennent vers leur ligne de base, manque du
## propriétaire (besoin social qui baisse). Sortie : état final, épisodes et lignes de journal
## marqués simulés, court résumé véridique.
##
## AUCUN APPRENTISSAGE : seuls les dictionnaires « needs » et « emotions » de l'état de l'esprit
## sont remplacés ; modèles (effets, Q, saut, concepts), carte cognitive, croyances et
## connaissances sont recopiés tels quels. Aucun autoload n'est nommé (scripts lancés par -s).

const STEP := 600.0                 ## pas de simulation (s de temps du monde)
const HOUR := 3600.0
const DAY := 86400.0
const MAX_HOURS := 168.0            ## plafond absolu de la simulation (7 jours)
const HUNGRY := 0.45                ## satiété en dessous de laquelle Lumi va manger
const SATED := 0.8                  ## satiété à laquelle il s'arrête
const MAX_BITES := 8                ## bouchées au plus par repas
const NAP_BELOW := 0.15             ## énergie : sieste en journée en dessous
const WAKE_ABOVE := 0.6             ## énergie pour se réveiller (hors nuit)
const MIN_NUTRITION := 0.1          ## nutrition moyenne observée d'une source « connue »
const MIN_TASTE := -0.1             ## … et goût pas désagréable (Lumi ne mange pas ce qu'il n'aime pas)
const CLOCK_PATH := "res://src/core/sim_clock.gd"

var seed := 0                       ## graine (tirée de la sauvegarde par Persistence)
var world = null                    ## World (facultatif) : repas réels et repousse
var cap_hours := MAX_HOURS


## Simule `elapsed` secondes de temps du monde à partir de t0.
## mind_state : dictionnaire Mind.to_save() (peut être vide) ; foods : clés d'objets connus
## comme nourrissants (voir known_foods()). Renvoie :
## {t0, t1, elapsed, requested, capped, steps, seed, needs, emotions, mind_state, slept_s, naps,
##  meals: [{t, keys, bites, nutrition}], bites, hungry_no_food, regrowth: {berries, fruits,
##  returned}, missing_owner, asleep_at_end, episodes, journal, summary}
## elapsed ≤ 0 (ou invalide) : rien n'est simulé, l'état est rendu tel quel.
func run(t0: float, elapsed: float, mind_state: Dictionary = {}, foods: Array = []) -> Dictionary:
	var res := {"t0": t0, "t1": t0, "elapsed": 0.0, "requested": elapsed, "capped": false, "steps": 0,
		"seed": seed, "needs": {}, "emotions": {}, "mind_state": mind_state, "slept_s": 0.0, "naps": 0,
		"meals": [], "bites": 0, "hungry_no_food": 0, "regrowth": {"berries": 0, "fruits": 0, "returned": 0},
		"missing_owner": 0.0, "asleep_at_end": false, "episodes": [], "journal": [], "summary": ""}
	if is_nan(t0) or is_nan(elapsed) or is_inf(t0) or elapsed <= 0.0:
		return res
	var dur := minf(elapsed, maxf(cap_hours, 0.0) * HOUR)
	if dur <= 0.0:
		return res
	var clock = load(CLOCK_PATH)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var needs := Needs.new()
	var emo := Emotions.new()
	var nd := _sub(mind_state, "needs", Needs.FORMAT)
	if not nd.is_empty():
		needs.from_dict(nd)
	var ed := _sub(mind_state, "emotions", Emotions.FORMAT)
	if not ed.is_empty():
		emo.from_dict(ed)
	var traits := Personality.new().traits
	var pd := _sub(mind_state, "personality", Personality.FORMAT)
	if pd.get("traits") is Dictionary:
		traits.merge(pd["traits"], true)
	var food_keys: Array[String] = []
	for f in foods:
		var k := str(f.get("key", "")) if f is Dictionary else str(f)
		if k != "" and not k in food_keys:
			food_keys.append(k)
	food_keys.sort()

	var before := _world_counts()
	var steps := int(ceil(dur / STEP - 1e-9))
	var asleep := false
	var sleep_from := -1.0
	var sleep_is_nap := false
	var episodes: Array = []
	var journal: Array = []
	var meals: Array = []
	var bites := 0
	var berries_eaten := 0
	var grown_eaten := 0
	var hungry_no_food := 0
	var slept := 0.0
	var naps := 0
	for i in steps:
		var ta := t0 + i * STEP
		var dt := minf(STEP, dur - i * STEP)
		var tm := ta + dt * 0.5
		var h := fposmod(tm, DAY) / HOUR
		var night := 1.0 - float(clock.daylight_at(h))
		var is_night := str(clock.phase_at(h)) == "night"
		# Sommeil : toute la nuit ; sieste si l'énergie est au plus bas.
		if asleep:
			if not is_night and needs.energy >= WAKE_ABOVE:
				asleep = false
				_close_sleep(episodes, journal, sleep_from, ta, sleep_is_nap)
		elif (is_night and needs.energy < 0.98) or needs.energy < NAP_BELOW:
			asleep = true
			sleep_from = ta
			sleep_is_nap = not is_night
			if sleep_is_nap:
				naps += 1
		var pose := "sleep"
		if not asleep:
			var r := rng.randf()
			pose = "walk" if r < 0.35 else ("sit" if r < 0.65 else "stand")
			if needs.satiety < HUNGRY:
				var meal := _meal(food_keys, needs, tm, rng)
				if int(meal.get("bites", 0)) > 0:
					pose = "act"
					meals.append(meal)
					bites += int(meal["bites"])
					berries_eaten += int(meal["berries"])
					grown_eaten += int(meal["grown"])
					var txt := "J'ai mangé %s à un endroit que je connaissais." % _plural(int(meal["bites"]), "une bouchée", "bouchées")
					episodes.append({"t_start": tm, "t_end": tm + minf(dt * 0.5, 300.0), "place": "", "kind": "repas",
						"summary": txt, "valence": 0.3, "arousal": 0.3, "importance": 0.2,
						"entities": meal["keys"], "simulated": true})
					journal.append({"t": tm, "kind": "repas", "text": txt, "simulated": true})
				else:
					hungry_no_food += 1
		else:
			slept += dt
		needs.tick(dt, {"pose": pose, "wet": 0.0, "cosy": asleep})
		emo.update_baselines(traits, needs, night)
		emo.tick(dt)
	var t1 := t0 + dur
	if asleep:
		_close_sleep(episodes, journal, sleep_from, t1, sleep_is_nap)
	if world != null:
		world.update_world(t1)
	var after := _world_counts()

	res["t1"] = t1
	res["elapsed"] = dur
	res["capped"] = dur < elapsed
	res["steps"] = steps
	res["needs"] = needs.to_dict()
	res["emotions"] = emo.to_dict()
	res["slept_s"] = slept
	res["naps"] = naps
	res["meals"] = meals
	res["bites"] = bites
	res["hungry_no_food"] = hungry_no_food
	res["regrowth"] = {
		"berries": maxi(0, int(after["berries"]) - int(before["berries"]) + berries_eaten),
		"fruits": maxi(0, int(after["fruits"]) - int(before["fruits"])),
		"returned": maxi(0, int(after["grown"]) - int(before["grown"]) + grown_eaten)}
	res["missing_owner"] = snappedf(clampf(1.0 - needs.social, 0.0, 1.0), 0.001)
	res["asleep_at_end"] = asleep
	if not mind_state.is_empty():
		var ms := mind_state.duplicate(true)
		if not nd.is_empty():
			ms["needs"] = needs.to_dict()
		if not ed.is_empty():
			ms["emotions"] = emo.to_dict()
		res["mind_state"] = ms
	var summary := _summary(res)
	res["summary"] = summary
	if dur >= STEP:   # une absence de quelques minutes n'encombre pas la mémoire
		episodes.append({"t_start": t0, "t_end": t1, "place": "", "kind": "absence", "summary": summary,
			"valence": 0.0, "arousal": 0.1, "importance": 0.5, "entities": [], "simulated": true})
		journal.append({"t": t1, "kind": "resume", "text": summary, "simulated": true})
	res["episodes"] = episodes
	res["journal"] = journal
	return res


## Clés des objets que Lumi sait nourrissants : instances (croyances) de concepts dont la
## nutrition et le goût moyens observés en goûtant sont bons (connaissances de l'esprit), et
## objets déjà goûtés avec profit (expériences « eat » de la mémoire). Triées, sans doublon.
static func known_foods(mind_state: Dictionary, experiences: Array = []) -> Array[String]:
	var cids := {}
	var sem := _sub(mind_state, "semantic", "lumi.semantic")
	var data: Variant = sem.get("data", {})
	if data is Dictionary:
		for k in data:
			var per: Variant = data[k]
			var st: Variant = per.get("eat") if per is Dictionary else null
			if st is Dictionary:
				var n := int(st.get("n", 0))
				var sum: Variant = st.get("sum", [])
				if n > 0 and (sum is Array or sum is PackedFloat32Array) and sum.size() > 5 \
						and float(sum[5]) / n >= MIN_NUTRITION and float(sum[4]) / n >= MIN_TASTE:
					cids[int(k)] = true
	var keys := {}
	var bel := _sub(mind_state, "beliefs", "lumi.beliefs")
	var insts: Variant = bel.get("instances", [])
	if insts is Array:
		for inst in insts:
			if inst is Dictionary and cids.has(int(inst.get("concept_id", -1))) and str(inst.get("key", "")) != "":
				keys[str(inst["key"])] = true
	for r in experiences:
		if r is Dictionary and str(r.get("verb", "")) == "eat" and str(r.get("instance_key", "")) != "":
			var fx: Variant = r.get("effects", [])
			if (fx is Array or fx is PackedFloat32Array) and fx.size() > 5 and float(fx[5]) >= MIN_NUTRITION \
					and float(fx[4]) >= MIN_TASTE:
				keys[str(r["instance_key"])] = true
	var out: Array[String] = []
	for k in keys:
		out.append(str(k))
	out.sort()
	return out


## Durée lisible : « 45 min », « 8 h 00 », « 3 jours ».
static func duration_text(s: float) -> String:
	var m := int(round(maxf(s, 0.0) / 60.0))
	if m < 60:
		return "%d min" % m
	if m < 48 * 60:
		return "%d h %02d" % [m / 60, m % 60]
	return "%d jours" % int(round(m / 1440.0))


# --- Interne ----------------------------------------------------------------------------------

## Un repas : Lumi va à une source connue qui a encore à manger et mange jusqu'à être rassasié.
func _meal(food_keys: Array[String], needs: Needs, t: float, rng: RandomNumberGenerator) -> Dictionary:
	var out := {"t": t, "keys": [], "bites": 0, "nutrition": 0.0, "berries": 0, "grown": 0}
	if world == null or food_keys.is_empty():
		return out
	world.update_world(t)   # repousse jusqu'à l'heure du repas
	var avail := []
	for k in food_keys:
		var e = world.entity_by_key(k)
		if _has_food(e):
			avail.append(e)
	if avail.is_empty():
		return out
	var e = avail[rng.randi_range(0, avail.size() - 1)]
	while int(out["bites"]) < MAX_BITES and needs.satiety < SATED:
		if not _has_food(e):
			avail.erase(e)
			if avail.is_empty():
				break
			e = avail[0]
			continue
		var nutrition := clampf(float(e.prop("edible", 0.0)), 0.0, 1.0)
		if e.state.has("berries"):
			e.state["berries"] = int(e.state["berries"]) - 1
			out["berries"] = int(out["berries"]) + 1
			world.refresh_entity_visual(e)
		else:
			world.consume_entity(e)
			# consume_entity date avec l'horloge courante : on remet l'heure simulée du repas.
			e.state["consumed_at"] = t
			if e.state.has("removed_at"):
				e.state["removed_at"] = t
			if bool(e.prop("grows", false)):
				out["grown"] = int(out["grown"]) + 1
		needs.eat(nutrition)
		out["bites"] = int(out["bites"]) + 1
		out["nutrition"] = float(out["nutrition"]) + nutrition
		if not e.key in out["keys"]:
			out["keys"].append(e.key)
	return out


static func _has_food(e) -> bool:
	if e == null or not e.present or bool(e.prop("alive", false)) or bool(e.state.get("held", false)):
		return false
	if float(e.prop("edible", 0.0)) <= 0.0:
		return false
	return int(e.state.get("berries", 1)) > 0


## Comptes du monde pour le résumé : baies, pommes sur les arbres, objets qui repoussent présents.
func _world_counts() -> Dictionary:
	var c := {"berries": 0, "fruits": 0, "grown": 0}
	if world == null:
		return c
	for k in world.entities:
		var e = world.entities[k]
		if not e.present or bool(e.prop("alive", false)):
			continue
		c["berries"] += int(e.state.get("berries", 0))
		c["fruits"] += int(e.state.get("fruits", 0))
		if bool(e.prop("grows", false)):
			c["grown"] += 1
	return c


static func _close_sleep(episodes: Array, journal: Array, from_t: float, to_t: float, nap: bool) -> void:
	var span := to_t - from_t
	if from_t < 0.0 or span <= 0.0:
		return
	var txt := ("J'ai fait une sieste d'environ %s." if nap else "J'ai dormi environ %s dans mon nid.") % duration_text(span)
	episodes.append({"t_start": from_t, "t_end": to_t, "place": "nid", "kind": "sommeil", "summary": txt,
		"valence": 0.2, "arousal": 0.05, "importance": 0.15, "entities": [], "simulated": true})
	journal.append({"t": to_t, "kind": "repos", "text": txt, "simulated": true})


## Résumé véridique, tiré uniquement des résultats de la simulation.
static func _summary(r: Dictionary) -> String:
	var parts: Array[String] = []
	var slept := float(r["slept_s"])
	if slept >= 1800.0:
		parts.append("j'ai dormi environ %s" % duration_text(round(slept / 1800.0) * 1800.0))
	var meals: Array = r["meals"]
	if not meals.is_empty():
		parts.append("j'ai mangé %s à des endroits que je connaissais" % _plural(meals.size(), "une fois", "fois"))
	elif int(r["hungry_no_food"]) > 0:
		parts.append("j'ai eu faim sans trouver de nourriture que je connaisse")
	var rg: Dictionary = r["regrowth"]
	var grew: Array[String] = []
	if int(rg["berries"]) > 0:
		grew.append("des baies")
	if int(rg["fruits"]) > 0:
		grew.append("des pommes")
	if int(rg["returned"]) > 0:
		grew.append("des plantes")
	if not grew.is_empty():
		var last: String = grew.pop_back()
		parts.append("%s ont repoussé" % (", ".join(grew) + " et " + last if not grew.is_empty() else last))
	var head := "Pendant ton absence (%s, résumé simulé)" % duration_text(float(r["elapsed"]))
	var text := head + (" : " + ", ".join(parts) + "." if not parts.is_empty() else ", rien de particulier ne s'est passé.")
	if float(r["missing_owner"]) >= 0.6 and float(r["elapsed"]) >= 3.0 * HOUR:
		text += " Tu m'as manqué."
	return text


static func _plural(n: int, one: String, many: String) -> String:
	return one if n == 1 else "%d %s" % [n, many]


## Sous-dictionnaire d'un module : par sa clé, sinon par son marqueur « format » (un niveau).
static func _sub(d: Dictionary, key: String, format: String) -> Dictionary:
	var v: Variant = d.get(key)
	if v is Dictionary and str(v.get("format", "")) == format:
		return v
	for k in d:
		var w: Variant = d[k]
		if w is Dictionary and str(w.get("format", "")) == format:
			return w
	return {}
