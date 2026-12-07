class_name Decision
extends RefCounted
## Choix de l'option suivante : génération des candidates (≤ MAX_CANDIDATES) depuis les percepts,
## les lieux, les frontières, les besoins et les intentions ; utilité = Q appris (QLearner) +
## soulagement des besoins prédit (EffectModel) + curiosité (nouveauté, désaccord, progrès
## d'apprentissage de la région « verbe|concept ») + engagement + habitude − coût ; choix softmax
## dont la température dépend des émotions ; raison du choix en français ; pile d'intentions
## interrompues (expiration, reprise) ; cache des prédictions par (concept, verbe, contexte).
## Les fonctions qui ont besoin de l'esprit reçoivent `m` (Mind, non typé).

const FORMAT := "lumi.decision"
const VERSION := 1
const FEATURE_DIM := 24
const MAX_CANDIDATES := 25
const STACK_MAX := 4
const RECENT_N := 6
const INTENTION_TTL := 240.0
const NUTRITION := 5
const TASTE := 4
const SMELL := 3
const WET := 8
const ACHIEVED := 9
const BASE := {"explore": 0.12, "investigate": 0.22, "interact": 0.24, "eat": 0.0, "rest": -0.05,
	"sleep": -0.35, "go_place": 0.0, "jump_onto": 0.08, "social": 0.1, "idle": 0.1}
const CURIOUS_REASON := {
	"look": "je voulais le regarder de près", "sniff": "je me demandais quelle odeur ça a",
	"touch": "je voulais savoir si c'est doux ou dur", "push": "je voulais voir si ça bouge",
	"pick_up": "je voulais savoir si je peux le porter", "drop": "je voulais voir ce qui se passe si je le pose",
	"throw": "je voulais voir jusqu'où ça va", "eat": "je me demandais si ça se mange",
	"shake": "je voulais voir si quelque chose tombe", "sit_on": "je voulais savoir si on peut s'asseoir dessus",
	"jump_into": "je voulais sauter dedans pour voir", "fill": "je voulais savoir si on peut y mettre de l'eau",
	"pour": "je voulais voir ce que l'eau lui ferait"}
const REQUEST_REASON := {"come_here": "tu m'as demandé de venir", "look": "tu m'as demandé de regarder",
	"sleep": "tu m'as dit d'aller dormir", "play": "tu m'as proposé de jouer"}
const HOLD_VERBS := ["drop", "throw", "fill"]
const PORTABLE_MAX := 0.5          ## taille normalisée max d'un objet qu'on tente de porter (≈ 0,3 m)

var q: QLearner
var rng := RandomNumberGenerator.new()
var stack: Array = []              ## intentions interrompues [{… describe(), expires, pushed}]
var habits := {}                   ## type -> PackedFloat32Array(24) (fréquences par heure, décroissantes)
var decisions := 0
var recent_types: Array = []       ## types des dernières options lancées (lassitude de la répétition)
var last := {}                     ## dernier choix : {type, label, reason, utility, probs, n}
var cache_hits := 0
var cache_misses := 0
var _cache := {}


func _init(p_seed := 11) -> void:
	q = QLearner.new(FEATURE_DIM, 0.1, 0.95, 0.0)
	rng.seed = p_seed


# --- Prédictions (cache) ----------------------------------------------------------------------------

func clear_cache() -> void:
	_cache.clear()


## Prédiction de l'ensemble d'effets, mise en cache par (concept, verbe, contexte) jusqu'à la
## prochaine mise à jour du modèle. Sans concept, la clé d'instance sert d'identité.
func predict(model: EffectModel, inst: Dictionary, verb: String, ctx: PackedFloat32Array) -> Dictionary:
	var cid := int(inst.get("concept_id", -1))
	var bits := 0
	for i in ctx.size():
		if ctx[i] > 0.5:
			bits |= 1 << i
	var key := ("c%d|%s|%d" % [cid, verb, bits]) if cid >= 0 else ("k%s|%s|%d" % [inst.get("key", ""), verb, bits])
	if _cache.has(key):
		cache_hits += 1
		return _cache[key]
	cache_misses += 1
	var f: PackedFloat32Array = inst.get("features", PackedFloat32Array())
	if f.size() != Features.APPEARANCE_DIM:
		f = PackedFloat32Array()
		f.resize(Features.APPEARANCE_DIM)
	var r := model.predict(Features.compose(f, verb, ctx))
	if _cache.size() > 2048:
		_cache.clear()
	_cache[key] = r
	return r


# --- Caractéristiques d'état φ(s, o) (24) ----------------------------------------------------------

## s : état de décision construit par Mind (needs, emo, hour, night, holding, wet, in_water, owner_recent).
func features(o: Option, s: Dictionary) -> PackedFloat32Array:
	var phi := PackedFloat32Array()
	phi.resize(FEATURE_DIM)
	var nd: Needs = s["needs"]
	var em: Emotions = s["emo"]
	var i := 0
	for n in Needs.NAMES:
		phi[i] = nd.value(n)
		i += 1
	for e in Emotions.NAMES:
		phi[i] = em.get_level(e)
		i += 1
	var h := float(s.get("hour", 12.0))
	phi[14] = sin(TAU * h / 24.0)
	phi[15] = cos(TAU * h / 24.0)
	phi[16] = float(s.get("night", 0.0))
	phi[17] = 1.0 if str(s.get("holding", "")) != "" else 0.0
	phi[18] = float(s.get("wet", 0.0))
	phi[19] = 1.0 if s.get("in_water", false) else 0.0
	phi[20] = float(s.get("owner_recent", 0.0))
	if o != null:
		phi[21] = clampf(float(o.feat.get("dist", 0.0)) / 20.0, 0.0, 1.0)
		phi[22] = clampf(float(o.feat.get("novelty", 0.0)), 0.0, 1.0)
		phi[23] = clampf(float(o.feat.get("disagreement", 0.0)) / 0.02, 0.0, 1.0)
	return phi


# --- Utilité -----------------------------------------------------------------------------------------

func utility(o: Option, s: Dictionary) -> float:
	var nd: Needs = s["needs"]
	var em: Emotions = s["emo"]
	var tr: Dictionary = s.get("traits", {})
	var p := {"base": float(BASE.get(o.type, 0.0))}
	if o.phi.size() == FEATURE_DIM:
		p["q"] = 0.5 * clampf(q.value(o.phi, o.type), -1.0, 1.5)
	p["relief"] = _relief(o, nd, em, tr, s)
	p["curiosity"] = _curiosity(o, em, tr, s)
	p["emotion"] = _emotion_bias(o, em, tr, s)
	var fat := em.get_level("fatigue")
	var fru := em.get_level("frustration")
	if s.get("current_sig", "") != "" and o.signature() == s["current_sig"]:
		p["engagement"] = 0.4 * (1.0 - 0.6 * fru)
	if o.resumed:
		p["resume"] = 0.2
	p["habit"] = 0.15 * habit(o.type, float(s.get("hour", 12.0)))
	p["variety"] = -0.6 * repetition(o.type)
	p["cost"] = -float(o.feat.get("dist", 0.0)) * (0.012 + 0.04 * fat) - (0.12 * fat if o.type == "jump_onto" else 0.0)
	if o.request != "":
		p["request"] = 1.2
	var u := 0.0
	for k in p:
		u += float(p[k])
	o.parts = p
	o.utility = u
	return u


func _relief(o: Option, nd: Needs, em: Emotions, tr: Dictionary, s: Dictionary) -> float:
	var pred: PackedFloat32Array = o.feat.get("pred", PackedFloat32Array())
	var fat := em.get_level("fatigue")
	match o.type:
		"eat":
			var nut := float(o.feat.get("pred_nutrition", pred[NUTRITION] if pred.size() > NUTRITION else 0.0))
			var taste := float(o.feat.get("pred_taste", pred[TASTE] if pred.size() > TASTE else 0.0))
			# Un mauvais goût appris dégoûte plus qu'un bon goût n'attire (aversion).
			var t_w := 0.5 if taste > 0.0 else 0.9
			return nut * (1.0 - nd.satiety) * 2.5 + taste * t_w * (1.0 - 0.5 * nd.satiety) - (0.3 if nd.satiety > 0.9 else 0.0)
		"rest":
			return (1.0 - nd.energy) * 0.7 + (1.0 - nd.comfort) * 0.4 + fat * 0.3 - 0.15
		"sleep":
			var r := pow(1.0 - nd.energy, 2.0) * 2.2 + float(s.get("night", 0.0)) * 0.4 * (1.0 - nd.energy) + fat * 0.6
			return r - (0.6 if nd.energy > 0.7 else 0.0)
		"social":
			return (1.0 - nd.social) * 0.8 * (0.5 + float(tr.get("sociability", 0.6))) + em.get_level("attachment") * 0.15
		"go_place":
			var nest := 0.3 * (1.0 - nd.comfort) if o.feat.get("nest", false) else 0.0
			return float(o.feat.get("valence", 0.0)) * 0.3 + nest
		"explore":
			return (1.0 - nd.stimulation) * 0.25 * float(o.feat.get("gain", 0.5))
		"interact", "investigate":
			var r2 := (1.0 - nd.stimulation) * 0.1
			if pred.size() > ACHIEVED:
				if o.verb == "sniff":
					r2 += maxf(pred[SMELL], 0.0) * 0.15
				if o.verb == "eat":
					r2 += pred[TASTE] * (0.1 if pred[TASTE] > 0.0 else 0.5) + pred[NUTRITION] * (1.0 - nd.satiety) * 1.5
				r2 -= maxf(pred[WET], 0.0) * 0.3 * float(tr.get("caution", 0.35))
				r2 -= 0.1 * (1.0 - clampf(pred[ACHIEVED], 0.0, 1.0))
			return r2
		"idle":
			return em.get_level("calm") * 0.15 + fat * 0.1
		"jump_onto":
			return (1.0 - nd.stimulation) * 0.1
	return 0.0


func _curiosity(o: Option, em: Emotions, tr: Dictionary, s: Dictionary) -> float:
	var cur := em.get_level("curiosity")
	var k := 0.5 + float(tr.get("curiosity", 0.6))
	var nov := float(o.feat.get("novelty", 0.0))
	var dis := clampf(float(o.feat.get("disagreement", 0.0)) / 0.02, 0.0, 1.0)
	var interest := float(o.feat.get("interest", 0.0))
	var c := 0.0
	match o.type:
		"explore":
			c = cur * 0.55 * float(o.feat.get("gain", 0.5)) + 0.1 * (1.0 - float(s.get("known_fraction", 0.0)))
		"investigate":
			c = cur * 0.8 * nov
		"interact":
			c = cur * (0.3 * nov + 0.5 * dis + 0.8 * interest)
		"eat":
			c = cur * 0.3 * interest
		"jump_onto":
			c = cur * 0.4 * (1.0 - float(o.feat.get("skill", 0.0)))
	return c * k


func _emotion_bias(o: Option, em: Emotions, tr: Dictionary, s: Dictionary) -> float:
	var fat := em.get_level("fatigue")
	var b := 0.0
	if o.type in ["rest", "sleep"]:
		b += 0.5 * fat
	elif o.type != "idle":
		b -= 0.25 * fat
	if o.type == "social" or (o.type == "go_place" and o.feat.get("nest", false)):
		b += 0.45 * em.get_level("sadness")
	if is_play(o):
		b += 0.6 * em.get_level("joy") * float(tr.get("playfulness", 0.6))
	if s.get("last_fail_sig", "") != "" and o.signature() == s["last_fail_sig"]:
		b -= 0.6 * em.get_level("frustration")
	if o.type in ["explore", "jump_onto"]:
		b += 0.15 * em.get_level("excitement")
	if o.type == "idle":
		b += 0.1 * em.get_level("calm")
	return b


static func is_play(o: Option) -> bool:
	return o.type == "jump_onto" or (o.type == "interact" and o.verb in Option.PLAY_VERBS)


# --- Choix ----------------------------------------------------------------------------------------------

## Probabilités softmax des candidates (calcule les utilités).
func probabilities(cands: Array, s: Dictionary) -> PackedFloat32Array:
	var scores := PackedFloat32Array()
	for o in cands:
		scores.append(utility(o, s))
	var em: Emotions = s["emo"]
	return MathX.softmax_probs(scores, em.temperature())


func choose(cands: Array, s: Dictionary) -> Option:
	if cands.is_empty():
		return null
	var probs := probabilities(cands, s)
	var r := rng.randf()
	var idx := probs.size() - 1
	var acc := 0.0
	for i in probs.size():
		acc += probs[i]
		if r <= acc:
			idx = i
			break
	var o: Option = cands[idx]
	o.reason = reason_for(o)
	decisions += 1
	last = {"type": o.type, "label": o.label_fr, "reason": o.reason, "utility": snappedf(o.utility, 0.001),
		"p": snappedf(probs[idx], 0.001), "n": cands.size(), "temperature": snappedf((s["emo"] as Emotions).temperature(), 0.001),
		"top": _top(cands, probs, 3)}
	return o


## Les `n` options les plus probables au moment du choix : [{label, type, p}] (panneau d'étude).
func _top(cands: Array, probs: PackedFloat32Array, n: int) -> Array:
	var order := range(probs.size())
	order.sort_custom(func(a: int, b: int) -> bool: return float(probs[a]) > float(probs[b]))
	var out := []
	for i in order.slice(0, n):
		var c: Option = cands[i]
		out.append({"label": c.label_fr, "type": c.type, "p": snappedf(float(probs[i]), 0.001)})
	return out


func reason_for(o: Option) -> String:
	if o.request != "":
		return str(REQUEST_REASON.get(o.request, "tu me l'as demandé"))
	if o.resumed:
		return "je reprends ce que je faisais avant"
	var dom := ""
	var best := 0.0
	for k in ["relief", "curiosity", "emotion", "habit", "q"]:
		if float(o.parts.get(k, 0.0)) > best:
			best = float(o.parts[k])
			dom = k
	match o.type:
		"explore":
			return "il y a par là des endroits que je ne connais pas encore"
		"investigate":
			return "quelque chose de nouveau a attiré mon attention"
		"interact":
			if dom == "relief":
				return "j'aime bien %s ça" % str(Option.VERB_FR.get(o.verb, o.verb)).replace("m'asseoir", "m'asseoir")
			if dom == "emotion" and is_play(o):
				return "j'avais envie de jouer"
			if dom == "habit":
				return "j'ai l'habitude de faire ça à cette heure-ci"
			if dom == "q":
				return "ça m'a souvent fait du bien"
			if o.verb == "throw" and o.feat.get("toward_water", false):
				return "je voulais savoir si ça flotte"
			return str(CURIOUS_REASON.get(o.verb, "je voulais voir ce qui se passe"))
		"eat":
			return "j'avais faim" if dom == "relief" else "ça a l'air bon"
		"rest":
			return "j'étais tout mouillé" if o.feat.get("wet", false) else "j'avais besoin de souffler"
		"sleep":
			return "j'étais très fatigué"
		"go_place":
			if o.feat.get("nest", false):
				return "j'avais envie de retrouver mon nid"
			return "j'aime bien cet endroit"
		"jump_onto":
			return "je voulais m'entraîner à sauter"
		"social":
			return "je me sentais un peu seul" if dom == "emotion" else "j'avais envie de te voir"
	return "je n'avais envie de rien de spécial"


## Part (0..1) des RECENT_N dernières options du même type : répéter lasse (besoin de stimulation).
func repetition(type: String) -> float:
	if recent_types.is_empty():
		return 0.0
	return float(recent_types.count(type)) / float(RECENT_N)


func note_started(type: String) -> void:
	recent_types.append(type)
	while recent_types.size() > RECENT_N:
		recent_types.pop_front()


# --- Habitudes ------------------------------------------------------------------------------------------

func note_habit(type: String, hour: float) -> void:
	var h := int(floor(hour)) % 24
	for k in habits:
		(habits[k] as PackedFloat32Array)[h] *= 0.98
	if not habits.has(type):
		var a := PackedFloat32Array()
		a.resize(24)
		habits[type] = a
	var arr: PackedFloat32Array = habits[type]
	arr[h] += 1.0
	habits[type] = arr


## Fréquence passée (0..1) de ce type d'option à cette heure ; 0 tant qu'il y a trop peu d'exemples.
func habit(type: String, hour: float) -> float:
	var h := int(floor(hour)) % 24
	var total := 0.0
	for k in habits:
		total += (habits[k] as PackedFloat32Array)[h]
	if total < 3.0 or not habits.has(type):
		return 0.0
	return (habits[type] as PackedFloat32Array)[h] / total


# --- Pile d'intentions interrompues ---------------------------------------------------------------------

func push_intention(o: Option, t: float, ttl := INTENTION_TTL) -> bool:
	if o == null or not o.resumable:
		return false
	var d := o.describe()
	d["expires"] = t + ttl
	d["pushed"] = t
	stack = stack.filter(func(x: Dictionary) -> bool: return x["sig"] != d["sig"])
	stack.append(d)
	while stack.size() > STACK_MAX:
		stack.pop_front()
	return true


## Intention valide au sommet de la pile ({} sinon) ; les intentions expirées sont oubliées.
func top_intention(t: float) -> Dictionary:
	stack = stack.filter(func(x: Dictionary) -> bool: return float(x["expires"]) > t)
	return stack[stack.size() - 1] if not stack.is_empty() else {}


func remove_intention(sig: String) -> void:
	stack = stack.filter(func(x: Dictionary) -> bool: return x["sig"] != sig)


# --- Génération des candidates ---------------------------------------------------------------------------

func generate(m) -> Array:
	var out: Array = []
	var t: float = m.now()
	var here: Vector3 = m.self_pos()
	var nd: Needs = m.needs
	var held: String = m.held_key()
	# 1. Requête du propriétaire.
	var req: Dictionary = m.social.pending_request(t)
	if not req.is_empty():
		var ro: Option = m.option_for_request(str(req["type"]))
		if ro != null:
			ro.request = str(req["type"])
			out.append(ro)
	# 2. Reprise d'une intention interrompue.
	var top := top_intention(t)
	if not top.is_empty():
		var ri: Option = m.rebuild_option(top)
		if ri != null:
			ri.resumed = true
			out.append(ri)
		else:
			remove_intention(str(top["sig"]))
	# 3. Frontières de la carte.
	for f in m.frontier_points(3):
		var eo := Option.explore(f["pos"])
		eo.feat = {"dist": _flat(here, f["pos"]), "gain": float(f["gain"])}
		out.append(eo)
	# 4. Objets connus : examiner, expérimenter, manger, sauter dessus.
	var n_inv := 0
	var n_int := 0
	var n_eat := 0
	var n_jump := 0
	var ctx: PackedFloat32Array = m.context_vector()
	for inst in _salient_instances(m, here, t, 7, held):
		var key: String = inst["key"]
		var cid := int(inst["concept_id"])
		var d := _flat(here, inst["pos"])
		var nov := float(inst.get("novelty", 0.0))
		var label: String = m.label_one(inst)
		if key != held and nov > 0.45 and n_inv < 2 and t - float(inst.get("last_interaction", 0.0)) > 60.0:
			var io := Option.investigate(key, label)
			io.feat = {"dist": d, "novelty": nov}
			io.concept_id = cid
			out.append(io)
			n_inv += 1
		# Intérêt (progrès attendu) d'abord, peu coûteux ; prédiction (désaccord) pour les 4 meilleurs.
		var pre_scored := []
		for verb in Features.VERBS:
			if _applicable(m, verb, inst, held):
				var reg0 := LearningProgress.region_key(verb, cid)
				pre_scored.append([float(m.progress.interest(reg0)) + rng.randf() * 0.2, verb, reg0])
		pre_scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		var scored := []
		for ps in pre_scored.slice(0, 4):
			var verb: String = ps[1]
			var reg: String = ps[2]
			var pr := predict(m.effects, inst, verb, ctx)
			var interest: float = m.progress.interest(reg)
			var dis := float(pr["disagreement"])
			scored.append([interest + clampf(dis / 0.02, 0.0, 1.0) * 0.8 + rng.randf() * 0.15, verb, pr, interest, dis, reg])
		scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		var taken := 0
		for sc in scored:
			if taken >= 2 or n_int >= 6:
				break
			var verb: String = sc[1]
			var plan: Dictionary = _means_ends(m, verb, inst, held)
			if plan.is_empty():
				continue
			var xo := Option.interact(key, verb, label, plan["pre"], plan.get("params", {}))
			xo.concept_id = cid
			xo.region = sc[5]
			xo.feat = {"dist": d + float(plan.get("extra", 0.0)), "novelty": nov, "interest": sc[3],
				"disagreement": sc[4], "pred": (sc[2] as Dictionary)["mean"],
				"toward_water": plan.get("params", {}).get("toward_water", false)}
			out.append(xo)
			taken += 1
			n_int += 1
		if key != held and nd.satiety < 0.92 and n_eat < 2:
			var sem: Semantic = m.semantic
			var pe := predict(m.effects, inst, "eat", ctx)
			var nut := float((pe["mean"] as PackedFloat32Array)[NUTRITION])
			var taste := float((pe["mean"] as PackedFloat32Array)[TASTE])
			if sem.count(cid, "eat") > 0:
				nut = sem.mean_fx(cid, "eat", Semantic.NUTRITION)
				taste = sem.mean_fx(cid, "eat", Semantic.TASTE)
			if nut > 0.12:
				var fo := Option.eat(key, label)
				fo.concept_id = cid
				fo.region = LearningProgress.region_key("eat", cid)
				fo.feat = {"dist": d, "pred_nutrition": nut, "pred_taste": taste, "novelty": nov,
					"interest": m.progress.interest(fo.region)}
				out.append(fo)
				n_eat += 1
		if key != held and n_jump < 2 and d < 14.0 and _climbable(m, inst):
			var jo := Option.jump_onto(key, label)
			jo.concept_id = cid
			jo.feat = {"dist": d, "novelty": nov, "skill": m.jump_skill.success_rate(15) if m.jump_skill.trial_count() > 0 else 0.0}
			out.append(jo)
			n_jump += 1
	# 5. Besoins du corps.
	var rest_o := Option.rest(Vector3.INF, "", 20.0 + 20.0 * (1.0 - nd.energy))
	rest_o.feat = {"dist": 0.0, "wet": float(m.proprio.get("wet", 0.0)) > 0.3}
	out.append(rest_o)
	var nest: Dictionary = m.beliefs.nearest_place(here, "nid")
	if nd.energy < 0.5 or (float(m.night()) > 0.5 and nd.energy < 0.75):
		var sp: Vector3 = nest["pos"] if not nest.is_empty() and _flat(here, nest["pos"]) < 45.0 else Vector3.INF
		var so := Option.sleep(sp)
		so.feat = {"dist": _flat(here, sp) if sp != Vector3.INF else 0.0}
		out.append(so)
	# 6. Lieux appris.
	if not nest.is_empty() and _flat(here, nest["pos"]) > 6.0:
		var go := Option.go_place(nest, "à " + m.place_label(nest))
		go.feat = {"dist": _flat(here, nest["pos"]), "nest": true, "valence": float(nest.get("valence", 0.0))}
		out.append(go)
	var fav: Dictionary = m.favorite_place(here)
	if not fav.is_empty():
		var fo2 := Option.go_place(fav, "à " + m.place_label(fav))
		fo2.feat = {"dist": _flat(here, fav["pos"]), "valence": float(fav.get("valence", 0.0))}
		out.append(fo2)
	# 7. Le propriétaire (la caméra) et la flânerie.
	var op: Vector3 = m.owner_point()
	var so2 := Option.social(op != Vector3.INF and _flat(here, op) > 8.0, 5.0)
	so2.feat = {"dist": maxf(_flat(here, op) - 5.0, 0.0) if op != Vector3.INF else 0.0}
	out.append(so2)
	var gestures := ["stretch", "look_around", "sit", "sniff_air", "yawn"]
	var idl := Option.idle(gestures[rng.randi_range(0, gestures.size() - 1)])
	idl.feat = {"dist": 0.0}
	out.append(idl)
	if out.size() > MAX_CANDIDATES:
		out = out.slice(0, MAX_CANDIDATES)
	return out


## Instances connues proches et saillantes (nouveauté, visibilité, proximité), l'objet tenu d'abord.
func _salient_instances(m, here: Vector3, t: float, n: int, held: String) -> Array:
	var scored := []
	var held_inst := {}
	for inst in m.beliefs.known_instances(900.0):
		if bool(inst.get("gone", false)):
			continue
		if inst["key"] == held:
			held_inst = inst
			continue
		var d := _flat(here, inst["pos"])
		if d > 22.0:
			continue
		var s := float(inst.get("novelty", 0.0)) + (0.3 if inst.get("visible", false) else 0.0) + 0.5 * (1.0 - d / 22.0) + rng.randf() * 0.2
		if t - float(inst.get("last_interaction", 0.0)) < 20.0:
			s -= 0.1   # on peut enchaîner une autre expérience sur le même objet (la lassitude est par région)
		scored.append([s, inst])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var out := []
	if not held_inst.is_empty():
		out.append(held_inst)
	for e in scored:
		if out.size() >= n:
			break
		out.append(e[1])
	return out


## Préconditions de corps d'un verbe sur une instance (jamais d'objet nommé).
func _applicable(m, verb: String, inst: Dictionary, held: String) -> bool:
	var is_held: bool = held != "" and inst["key"] == held
	if is_held:
		return verb in HOLD_VERBS and (verb != "fill" or m.knows_water())
	match verb:
		"drop", "throw", "fill", "pick_up":
			if not _portable(m, inst):
				return false
			if verb == "fill":
				var sem: Semantic = m.semantic
				var cid := int(inst["concept_id"])
				if not m.knows_water() or (sem.count(cid, "fill") >= 2 and sem.success_rate(cid, "fill") <= 0.0):
					return false
			return true
		"pour":
			return m.knows_water() and (m.container_full or not m.semantic.containers().is_empty())
	return true


func _portable(m, inst: Dictionary) -> bool:
	var f: PackedFloat32Array = inst.get("features", PackedFloat32Array())
	if f.size() < Features.APPEARANCE_DIM or f[6] > PORTABLE_MAX or f[12] > 0.5:
		return false
	var sem: Semantic = m.semantic
	var cid := int(inst["concept_id"])
	return sem.count(cid, "pick_up") < 2 or sem.success_rate(cid, "pick_up") > 0.0


func _climbable(m, inst: Dictionary) -> bool:
	var sem: Semantic = m.semantic
	var cid := int(inst["concept_id"])
	if sem.climbable(cid) > 0.0:
		return true
	var f: PackedFloat32Array = inst.get("features", PackedFloat32Array())
	# Apparence : assez plat et de taille moyenne (≈ 0,25 à 0,9 m) ; l'essai dira le reste.
	return f.size() >= Features.APPEARANCE_DIM and f[9] > 0.45 and f[6] > 0.48 and f[6] < 0.75 and sem.count(cid, "sit_on") == 0


## Sous-buts par moyens-fins : {pre: étapes, params, extra: distance supplémentaire} ou {} si
## impossible. pour exige un récipient plein (prendre un récipient appris → eau → remplir) ;
## throw/drop/fill exigent un objet tenu ; prendre exige des mains libres.
func _means_ends(m, verb: String, inst: Dictionary, held: String) -> Dictionary:
	var key: String = inst["key"]
	var is_held: bool = held != "" and key == held
	var free_hands: Array = [] if held == "" else [{"do": "act", "verb": "drop", "key": "", "optional": true}]
	var pick := [{"do": "nav", "key": key, "stop": 0.3, "pace": "walk"}, {"do": "act", "verb": "pick_up", "key": key}]
	var water := {"do": "nav", "water": true, "stop": 0.7, "pace": "walk"}
	var here: Vector3 = m.self_pos()
	var wpos: Vector3 = m.nearest_water(inst["pos"]) if m.knows_water() else Vector3.INF
	var wextra := _flat(inst["pos"], wpos) if wpos != Vector3.INF else 0.0
	match verb:
		"pick_up":
			return {"pre": free_hands}
		"drop":
			return {"pre": [] if is_held else free_hands + pick}
		"throw":
			var to_water: bool = wpos != Vector3.INF and wextra < 25.0 and rng.randf() < 0.6
			var pre: Array = [] if is_held else free_hands + pick
			if to_water:
				pre.append(water)
			return {"pre": pre, "params": {"toward_water": to_water}, "extra": wextra if to_water else 0.0}
		"fill":
			if wpos == Vector3.INF:
				return {}
			var pre2: Array = [] if is_held else free_hands + pick
			pre2.append(water)
			return {"pre": pre2, "extra": wextra}
		"pour":
			if m.container_full and held != "":
				return {"pre": []}
			var wp: Vector3 = m.nearest_water(here)
			if wp == Vector3.INF:
				return {}
			var conts: Array = m.semantic.containers()
			if held != "" and int(m.beliefs.instance(held).get("concept_id", -1)) in conts:
				return {"pre": [water, {"do": "act", "verb": "fill", "key": ""}], "extra": 2.0 * _flat(here, wp)}
			var best := {}
			var bd := INF
			for c in conts:
				for ci in m.beliefs.instances_of_concept(int(c)):
					if bool(ci.get("gone", false)) or ci["key"] == key:
						continue
					var dd := _flat(here, ci["pos"])
					if dd < bd and dd < 30.0:
						bd = dd
						best = ci
			if best.is_empty():
				return {}
			var ck: String = best["key"]
			var pre3: Array = free_hands + [{"do": "nav", "key": ck, "stop": 0.3, "pace": "walk"},
				{"do": "act", "verb": "pick_up", "key": ck}, water, {"do": "act", "verb": "fill", "key": ""}]
			return {"pre": pre3, "extra": bd + _flat(best["pos"], wp) + _flat(wp, inst["pos"])}
	return {"pre": []}


static func _flat(a: Vector3, b: Vector3) -> float:
	if a == Vector3.INF or b == Vector3.INF:
		return 0.0
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- Persistance ----------------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	var h := {}
	for k in habits:
		h[k] = Array(habits[k])
	return {"format": FORMAT, "version": VERSION, "q": q.to_dict(), "stack": stack.duplicate(true), "habits": h,
		"decisions": decisions, "rng_state": rng.state, "recent": recent_types.duplicate()}


func from_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	var qq: Variant = QLearner.from_dict(d.get("q", {}))
	if qq != null:
		q = qq
	var st: Variant = d.get("stack", [])
	stack = (st as Array).duplicate(true) if st is Array else []
	habits.clear()
	var h: Dictionary = d.get("habits", {})
	for k in h:
		habits[str(k)] = PackedFloat32Array(h[k])
	decisions = int(d.get("decisions", 0))
	var rt: Variant = d.get("recent", [])
	recent_types = (rt as Array).duplicate() if rt is Array else []
	if d.has("rng_state"):
		rng.state = int(d["rng_state"])
	_cache.clear()
	return true
