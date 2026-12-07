class_name Mind
extends Node
## L'esprit de Lumi : orchestration des sens, des besoins, des émotions, de la décision, des
## options et de l'apprentissage en ligne (contrat §5, mind_spec.md).
##
## PRINCIPE : l'esprit ne lit jamais `kind`, `props`, `state` des entités ni WorldLayout. Il ne
## connaît que Beliefs/Perception (apparence bruitée, positions estimées, événements), la
## proprioception du corps (get_proprio) et ce que renvoie creature.perform() (vecteur d'effets
## `v`, `events`, `fail`). world.entity_by_key() ne sert qu'à désigner la cible d'un geste.
##
## Cadences : perception 5 Hz, besoins/émotions 5 Hz, décision ≈ 1 Hz et sur événement (fin ou
## échec d'option, événement saillant, message) ; poll() du modèle d'effets à chaque image,
## entraînement asynchrone (WorkerThreadPool) toutes les TRAIN_EVERY s ; métriques par minute.
## Les autoloads (SimClock, Log) sont résolus à l'exécution (scripts lancés par -s).

signal option_started(info: Dictionary)
signal option_finished(info: Dictionary)
signal moment(kind: String, text: String)
## Lumi veut poser une question au propriétaire : {kind: "object"|"owner_name", key, label, concept_id}.
signal wonder(info: Dictionary)

const FORMAT := "lumi.mind"
const VERSION := 1
const SNAPSHOT_NAME := "mind"
const BELIEFS_SNAPSHOT := "mind_beliefs"   ## croyances, sauvegardées à part (voir to_save)
const PERCEPTION_DT := 0.2
const AFFECT_DT := 0.2
const DECISION_DT := 1.0
const MIN_COMMIT := 2.5          ## s avant de remettre en cause une option (hors urgence)
const SWITCH_MARGIN := 0.3       ## une autre option doit faire mieux d'autant pour interrompre
const RUNNING_EVAL_DT := 2.0     ## s entre deux réévaluations d'une option en cours
const SALIENT := 0.72            ## saillance d'un événement qui provoque une décision immédiate
const TRAIN_EVERY := 4.0
const TRAIN_STEPS := 64
const METRIC_EVERY := 60.0
const TAU_UNIT := 10.0           ## s : unité de durée du Q-learning SMDP
const GESTURE_COOLDOWN := 5.0
const FOCUS_WINDOW := 20.0       ## s : l'objet regardé ou manipulé reste l'objet d'attention
## Échecs moteurs : le geste n'a pas eu lieu, rien n'est appris sur le monde.
const MOTOR_FAILS := ["trop loin", "occupé", "absent", "pas de cible", "pas de monde", "verbe inconnu"]
const BODY_REACH := 0.55         ## m : portée d'un geste au-delà du bord de l'objet (contrat §3)
const FX_SOUND := 1
const FX_LIGHT := 2
const FX_SMELL := 3
const FX_TASTE := 4
const FX_NUTRITION := 5
const FX_WET := 8
const EVENT_TEXT := {"sank": "ça a coulé", "floats": "ça flotte", "fled": "ça s'est enfui", "filled": "ça s'est rempli d'eau",
	"bloomed": "ça a fleuri", "yuck": "ce n'était pas mangeable", "ouch": "c'était trop dur", "fruit_fell": "un fruit est tombé",
	"cone_fell": "une pomme de pin est tombée", "light_on": "ça s'est allumé", "light_off": "ça s'est éteint",
	"scatter": "tout s'est envolé", "held": "je l'ai pris", "splash": "ça a fait plouf", "glow": "ça s'est mis à luire",
	"spores": "un petit nuage s'est envolé", "dispersed": "ça s'est éparpillé", "swing": "ça s'est balancé",
	"sit": "je me suis assis dessus", "ate": "je l'ai mangé", "smell": "ça avait une odeur", "rustle": "ça a bruissé",
	"moved": "ça a bougé", "wet_thing": "c'est tout mouillé", "sound": "ça a fait du bruit"}
const NOTABLE_EVENTS := ["sank", "floats", "fled", "filled", "bloomed", "yuck", "ouch", "fruit_fell", "cone_fell",
	"light_on", "scatter", "held", "ate", "glow", "spores", "sit"]

var world
var creature
var store: MemoryStore
var journal: Journal
var beliefs: Beliefs
var perception: Perception
var needs := Needs.new()
var emotions := Emotions.new()
var personality := Personality.new()
var rewards := Rewards.new()
var social := Social.new()
var semantic := Semantic.new()
var decision := Decision.new()
var effects: EffectModel
var progress := LearningProgress.new()
var jump_skill := JumpSkill.new()
var rng := RandomNumberGenerator.new()
var current: Option = null
var container_full := false      ## croyance : l'objet tenu contient de l'eau (après un « remplir » réussi)
var proprio := {}
var enabled := true

var _ready_ok := false
var _clock: Node = null
var _acc_p := 0.0
var _acc_a := 0.0
var _acc_d := 0.0
var _asked := {}                  ## question ouverte : {kind, key, t} (vide si aucune)
var _wondered := {}               ## concept_id -> true : déjà demandé pendant cette session
var _last_wonder_t := -1000.0
var _last_owner_msg_t := -1000.0
var _born_t := 0.0
var _acc_train := 0.0
var _acc_metric := 0.0
var _decide_now := false
var _last_event_id := 0
var _salience := 0.0
var _last_fail_sig := ""
var _fail_streak := {}           ## signature -> échecs successifs
var _sleeping := false
var _sleep_t := 0.0
var _wake_request := false
var _pending_jump := {}
var _acting := 0
var _frontier_cache: Array = []
var _frontier_t := -100.0
var _water := {}                 ## index de cellule -> true : bords d'eau vus sur la carte
var _water_scan := 0
var _firsts := {}                ## « verbe|concept » -> true (premières fois déjà notées)
var _facts := {}                 ## concept -> {fait canonique: true}
var _discoveries: Array = []     ## [{t, text}]
var _moments: Array = []         ## [{t, text}]
var _request_target := {}        ## requête -> cible donnée par le propriétaire (lieu, objet)
var _name_gender := {}           ## concept -> "f" | "m"
var _last_pos := Vector3.INF
var _last_gesture_t := -100.0
var _last_eval_t := -100.0
var _last_train_samples := 0
var _interacted := {}            ## clés d'instances avec lesquelles Lumi a agi
var _radius_cap := {}            ## clé -> rayon maximal appris d'un « trop loin » du corps
var _stats := {}
var _err_log := PackedFloat32Array()
var _links: Array = []


# --- Mise en place ----------------------------------------------------------------------------------

func setup(p_world, p_creature, p_store: MemoryStore) -> void:
	world = p_world
	creature = p_creature
	store = p_store
	_clock = _autoload("SimClock")
	rng.seed = 20261207
	effects = EffectModel.new(7)
	beliefs = Beliefs.new()
	perception = Perception.new()
	perception.setup(world, creature, beliefs)
	journal = Journal.new(store) if store != null else null
	_reset_stats()
	for s in [["arrived", _on_arrived], ["jump_finished", _on_jump_finished]]:
		if creature != null and creature.has_signal(s[0]) and not creature.is_connected(s[0], s[1]):
			creature.connect(s[0], s[1])
			_links.append(s)
	var loaded := false
	if store != null and store.is_open():
		loaded = load_from_store()
		if not loaded:
			_habits_from_episodes()
	if not loaded:
		_birth()
	_last_event_id = beliefs.last_event_id()
	_born_t = now()
	_last_pos = self_pos()
	proprio = creature.get_proprio() if creature != null else {}
	_ready_ok = true


func _birth() -> void:
	var p := self_pos()
	if beliefs.nearest_place(p, "nid").is_empty():
		var pl := beliefs.add_place("mon nid", "nid", p)
		pl["valence"] = 0.5
		if store != null and store.is_open():
			store.add_place({"name": "mon nid", "pos": p, "kind": "nid", "valence": 0.5, "visits": 1})
	_note(Journal.KIND_PLACE, "Je me suis réveillé dans mon nid pour la première fois", 0.7)


func teardown() -> void:
	_ready_ok = false
	if perception:
		perception.teardown()
	if effects:
		effects.cancel()
	for s in _links:
		if is_instance_valid(creature) and creature.is_connected(s[0], s[1]):
			creature.disconnect(s[0], s[1])
	_links.clear()


func _exit_tree() -> void:
	teardown()


## Position de la caméra : le propriétaire, « hors du monde ». Appelé par l'assemblage.
func set_owner_view(pos: Vector3) -> void:
	social.set_owner_view(pos)


# --- Boucle ------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _ready_ok or not enabled or creature == null or not is_instance_valid(creature):
		return
	var t0 := Time.get_ticks_usec()
	if effects.poll():
		decision.clear_cache()
		_stats["model_updates"] += 1
	_acc_p += delta
	_acc_a += delta
	_acc_d += delta
	_acc_train += delta
	_acc_metric += delta
	_track_motion()
	if _acc_p >= PERCEPTION_DT:
		_acc_p = minf(_acc_p - PERCEPTION_DT, PERCEPTION_DT)
		var tp := Time.get_ticks_usec()
		proprio = creature.get_proprio()
		perception.tick(PERCEPTION_DT)
		_consume_events()
		_scan_water(1024)
		_maybe_wonder()
		_acc_stat("perception", Time.get_ticks_usec() - tp)
	if _acc_a >= AFFECT_DT:
		_tick_affect(_acc_a)
		_acc_a = 0.0
	if current != null and current.is_running():
		current.update(self, delta)
		if not current.is_running():
			_end_option(current)
			_decide_now = true
	if _decide_now or _acc_d >= DECISION_DT:
		var td := Time.get_ticks_usec()
		_acc_d = 0.0
		_decide_now = false
		_decide()
		_acc_stat("decision", Time.get_ticks_usec() - td)
	elif now() - _frontier_t > 8.0 and _acc_d > 0.4 and _acc_d < 0.6:
		_refresh_frontiers()
	if _acc_train >= TRAIN_EVERY:
		_acc_train = 0.0
		_maybe_train()
	if _acc_metric >= METRIC_EVERY:
		_acc_metric = 0.0
		_metrics()
	_acc_stat("frame", Time.get_ticks_usec() - t0)


func _acc_stat(name: String, us: int) -> void:
	_stats[name + "_us"] += us
	_stats[name + "_n"] += 1
	_stats[name + "_max_us"] = maxi(int(_stats[name + "_max_us"]), us)


func _track_motion() -> void:
	var p := self_pos()
	if _last_pos != Vector3.INF:
		var d := Vector2(p.x - _last_pos.x, p.z - _last_pos.z).length()
		if d < 2.0:
			_stats["distance"] += d
	_last_pos = p


# --- Accès pour Decision et Option (duck typing) --------------------------------------------------

func now() -> float:
	return float(_clock.get("world_time")) if _clock != null else Time.get_ticks_msec() / 1000.0


func hours() -> float:
	return fposmod(now(), 86400.0) / 3600.0


## 0 jour … 1 nuit, d'après la lumière ambiante (ce que Lumi voit, pas une horloge cachée).
func night() -> float:
	if _clock != null and _clock.has_method("daylight"):
		return 1.0 - float(_clock.call("daylight"))
	return 0.0


func self_pos() -> Vector3:
	return creature.global_position if creature != null and is_instance_valid(creature) else Vector3.ZERO


func held_key() -> String:
	return str(creature.get_proprio().get("holding", "")) if creature != null else ""


func is_busy() -> bool:
	return _acting > 0 or not _pending_jump.is_empty() or creature.is_acting() or creature.get_pose() == "jump"


func wake_requested() -> bool:
	return _wake_request


## Contexte du modèle d'effets (5) : tient quelque chose, récipient plein, dans l'eau, près de
## l'eau connue, nuit.
func context_vector() -> PackedFloat32Array:
	var p := self_pos()
	var h := held_key()
	return Features.context({"holding": h != "", "container_full": container_full and h != "",
		"in_water": bool(proprio.get("in_water", false)), "near_water": _near_water(p, 1.6), "night": night() > 0.5})


## Rayon horizontal estimé d'un objet d'après son apparence perçue (bruitée). La taille apparente
## est l'étendue de l'objet, sauf pour une chose dressée et mince (allongée et pas du tout plate :
## tronc, tige, poteau) dont elle est surtout la hauteur. Plafonné par ce que le corps a appris
## (« trop loin » à telle distance).
func target_radius(key: String) -> float:
	var f: PackedFloat32Array = beliefs.instance(key).get("features", PackedFloat32Array())
	var r := 0.1
	if f.size() >= Features.APPEARANCE_DIM:
		var upright := clampf((f[8] - 0.4) / 0.15, 0.0, 1.0) * clampf((0.2 - f[9]) / 0.1, 0.0, 1.0)
		r = Features.denormalize_size(f[6]) * lerpf(0.85, 0.13, upright)
	if _radius_cap.has(key):
		r = minf(r, float(_radius_cap[key]))
	return clampf(r, 0.03, 2.5)


## Le corps a répondu « trop loin » : l'objet est plus petit qu'estimé (ou a bougé).
func _learn_too_far(key: String) -> void:
	var inst := beliefs.instance(key)
	if key == "" or inst.is_empty():
		return
	var here := self_pos()
	var p: Vector3 = inst["pos"]
	var d := Vector2(p.x - here.x, p.z - here.z).length()
	_radius_cap[key] = maxf(minf(target_radius(key), d - BODY_REACH - 0.08), 0.03)


func knows_water() -> bool:
	return not _water.is_empty()


## Bord d'eau connu le plus proche (Vector3.INF si aucune eau vue).
func nearest_water(p: Vector3) -> Vector3:
	var best := Vector3.INF
	var bd := INF
	var n := CognitiveMap.N
	for i in _water:
		var x := float(int(i) % n) - CognitiveMap.HALF + 0.5
		var z := float(int(i) / n) - CognitiveMap.HALF + 0.5
		var d := (x - p.x) * (x - p.x) + (z - p.z) * (z - p.z)
		if d < bd:
			bd = d
			best = Vector3(x, beliefs.map.estimated_height(x, z, p.y), z)
	return best


func _near_water(p: Vector3, r: float) -> bool:
	var w := nearest_water(p)
	return w != Vector3.INF and Vector2(w.x - p.x, w.z - p.z).length() <= r


## Point au sol devant le propriétaire (la caméra), dans la zone praticable.
func owner_point() -> Vector3:
	if not social.has_owner_view():
		return Vector3.INF
	var o := social.owner_view
	var x := clampf(o.x, -54.0, 54.0)
	var z := clampf(o.z, -54.0, 54.0)
	return Vector3(x, beliefs.map.estimated_height(x, z, self_pos().y), z)


func frontier_points(n: int) -> Array:
	var t := now()
	if _frontier_cache.is_empty() and t - _frontier_t > 1.0:
		_refresh_frontiers()
	return _frontier_cache.slice(0, n)


## Frontières de la carte (coûteux : ≈ 2-3 ms) recalculées toutes les 8 s, hors des images de décision.
func _refresh_frontiers() -> void:
	var tf := Time.get_ticks_usec()
	_frontier_t = now()
	_frontier_cache = []
	for c in beliefs.map.frontier_clusters(self_pos(), 6):
		_frontier_cache.append({"pos": c["pos"], "gain": clampf(float(c.get("gain", 10.0)) / 30.0, 0.1, 1.0)})
	_acc_stat("frontier", Time.get_ticks_usec() - tf)


func favorite_place(here: Vector3) -> Dictionary:
	var best := {}
	var bs := 0.15
	for p in beliefs.places:
		if str(p["kind"]) == "nid":
			continue
		var pp: Vector3 = p["pos"]
		if Vector2(pp.x - here.x, pp.z - here.z).length() < 6.0:
			continue
		var s := float(p.get("valence", 0.0)) + 0.05 * minf(float(p.get("visits", 0)), 6.0)
		if s > bs:
			bs = s
			best = p
	return best


func place_label(p: Dictionary) -> String:
	if str(p.get("name", "")) != "":
		return str(p["name"])
	match str(p.get("kind", "")):
		"nid":
			return "mon nid"
		"manger":
			return "l'endroit où j'ai mangé"
		"eau":
			return "l'eau"
		"jeu":
			return "mon coin de jeu"
	return "un endroit que j'aime"


func label_one(inst: Dictionary) -> String:
	var cid := int(inst.get("concept_id", -1))
	var nm := beliefs.concepts.name_of(cid) if cid >= 0 else ""
	return Semantic.label_one(nm, inst.get("features", PackedFloat32Array()), str(_name_gender.get(beliefs.concepts.resolve(cid) if cid >= 0 else -1, "")))


func label_many(cid: int) -> String:
	if cid < 0:
		return "les choses"
	return Semantic.label_for(beliefs.concepts.name_of(cid), beliefs.concepts.prototype(cid))


# --- Décision -----------------------------------------------------------------------------------------

func _state(t: float) -> Dictionary:
	var since := social.time_since_message(t)
	return {"t": t, "hour": hours(), "night": night(), "needs": needs, "emo": emotions, "traits": personality.traits,
		"holding": held_key(), "wet": float(proprio.get("wet", 0.0)), "in_water": bool(proprio.get("in_water", false)),
		"owner_recent": clampf(1.0 - since / 300.0, 0.0, 1.0) if since != INF else 0.0,
		"current_sig": current.signature() if current != null and current.is_running() else "",
		"last_fail_sig": _last_fail_sig, "known_fraction": beliefs.map.known_fraction()}


func _decide() -> void:
	var t := now()
	var running := current != null and current.is_running()
	var req := social.pending_request(t)
	if running:
		if is_busy():
			return
		if not current.interruptible and req.is_empty() and _salience < 0.95:
			return
		if t - current.t_start < MIN_COMMIT and _salience < SALIENT and req.is_empty():
			return
		# Réévaluation d'une option en cours : toutes les 2 s (coût), tout de suite si urgence.
		if t - _last_eval_t < RUNNING_EVAL_DT and _salience < SALIENT and req.is_empty():
			return
	_last_eval_t = t
	var s := _state(t)
	var tg := Time.get_ticks_usec()
	var cands := decision.generate(self)
	_acc_stat("generate", Time.get_ticks_usec() - tg)
	if running:
		var sig := current.signature()
		cands = cands.filter(func(o: Option) -> bool: return o.signature() != sig)
		cands.append(current)
	for o in cands:
		o.phi = decision.features(o, s)
	_stats["evaluations"] += 1
	var choice: Option
	if running:
		# Engagement : on ne quitte l'option en cours que pour bien mieux, une requête ou un
		# événement saillant (pas de papillonnage).
		decision.probabilities(cands, s)
		var best: Option = null
		for o in cands:
			if o != current and (best == null or o.utility > best.utility):
				best = o
		var margin := SWITCH_MARGIN * (0.4 if _salience >= SALIENT or not req.is_empty() else 1.0)
		if best == null or best.utility < current.utility + margin:
			_salience = 0.0
			return
		choice = best
		choice.reason = decision.reason_for(choice)
		decision.decisions += 1
		_stats["switches"] += 1
	else:
		choice = decision.choose(cands, s)
	_salience = 0.0
	if choice == null or choice == current:
		return
	_stats["decisions"] += 1
	if running:
		if current.resumable and current.progress_ratio() > 0.0:
			decision.push_intention(current, t)
			_stats["interruptions"] += 1
		current.abort(self, "interrompu")
		_end_option(current)
	_start_option(choice)


func _start_option(o: Option) -> void:
	var t := now()
	o.t_start = t
	o.status = Option.RUNNING
	o.needs_start = needs.as_dict()
	o.feat["concepts_start"] = beliefs.concepts.size()
	o.feat["places_start"] = beliefs.places.size()
	o.feat["wet_start"] = float(proprio.get("wet", 0.0))
	current = o
	decision.note_habit(o.type, hours())
	decision.note_started(o.type)
	_stats["options_started"] += 1
	var bt: Dictionary = _stats["by_type"]
	bt[o.type] = int(bt.get(o.type, 0)) + 1
	if o.target_key != "":
		beliefs.set_focus(o.target_key)
	if o.resumed:
		decision.remove_intention(o.signature())
	if o.request != "" and not o.feat.has("search_request"):
		social.complete_request(o.request)
	if Decision.is_play(o):
		emotions.impulse("excitement", 0.15, "jouer", t)
	_log("debug", "option : %s (%s) — %s" % [o.type, o.label_fr, o.reason])
	option_started.emit({"type": o.type, "label": o.label_fr, "reason": o.reason, "utility": o.utility})


func _end_option(o: Option) -> void:
	if o.feat.get("_ended", false):
		return
	o.feat["_ended"] = true
	var t := now()
	if o.t_end <= 0.0:
		o.t_end = t
	var dur := maxf(t - o.t_start, 0.1)
	var ok := o.status == Option.DONE
	var sig := o.signature()
	# --- Récompense multi-canal (habituée, plafonnée ; jamais l'erreur brute) ---
	var raw := {}
	var dn := 0.0
	for n in Needs.NAMES:
		var before := float(o.needs_start.get(n, needs.value(n)))
		dn += (needs.value(n) - before) * (1.5 - before)
	raw["needs"] = dn
	raw["learning"] = float(o.feat.get("lp_sum", 0.0))
	raw["discovery"] = 0.5 * float(beliefs.concepts.size() - int(o.feat.get("concepts_start", beliefs.concepts.size()))) \
		+ 0.5 * float(beliefs.places.size() - int(o.feat.get("places_start", beliefs.places.size()))) \
		+ 0.3 * float(o.feat.get("firsts", 0))
	raw["skill"] = float(o.feat.get("skill_sum", 0.0))
	raw["sensory"] = float(o.feat.get("sensory", 0.0))
	raw["social"] = float(o.feat.get("social", 0.0))
	if o.type == "explore" and ok:
		raw["discovery"] = float(raw["discovery"]) + 0.3
	raw["success"] = 1.0 if ok else 0.0
	raw["failure"] = 1.0 if o.status == Option.FAILED else 0.0
	raw["wet"] = maxf(float(proprio.get("wet", 0.0)) - float(o.feat.get("wet_start", 0.0)), 0.0)
	raw["frustration"] = 0.5 * emotions.get_level("frustration")
	raw["fatigue"] = emotions.get_level("fatigue") * minf(dur / 60.0, 1.0) * 0.5
	var key := o.region if o.region != "" else o.type + "|" + o.target_key
	var rr := rewards.compute(raw, key, t)
	var r := float(rr["total"])
	# --- Q-learning SMDP sur la durée réelle ---
	if o.phi.size() == Decision.FEATURE_DIM:
		var phi_end := decision.features(null, _state(t))
		decision.q.update(o.phi, o.type, r, dur / TAU_UNIT, phi_end, Option.TYPES, false)
	# --- Émotions sur l'issue ---
	if ok:
		var streak := int(_fail_streak.get(sig, 0))
		emotions.impulse("joy", 0.08 + (0.3 if streak >= 2 else 0.0), "réussir" if streak < 2 else "réussir après plusieurs essais", t)
		emotions.impulse("frustration", -0.3, "réussir", t)
		_fail_streak.erase(sig)
	elif o.status == Option.FAILED:
		var streak2 := int(_fail_streak.get(sig, 0)) + 1
		_fail_streak[sig] = streak2
		_last_fail_sig = sig
		emotions.impulse("frustration", 0.12 * streak2, "échouer à " + o.label_fr, t)
		if streak2 >= 3:
			emotions.impulse("sadness", 0.1, "des échecs répétés", t)
			personality.on_event("frustration", t)
		if _fail_streak.size() > 64:
			_fail_streak.clear()
	# --- Épisode (une option = un épisode) ---
	var summary := _episode_summary(o)
	var valence := clampf(r / 1.5, -1.0, 1.0)
	var first := int(o.feat.get("firsts", 0)) > 0
	var importance := clampf(0.1 + 0.4 * minf(float(o.feat.get("max_err", 0.0)) / 0.1, 1.0) + (0.3 if first else 0.0)
		+ 0.2 * absf(valence) + 0.2 * emotions.get_level("surprise"), 0.0, 1.0)
	if store != null and store.is_open() and o.status != Option.ABORTED or (o.status == Option.ABORTED and dur > 5.0 and store != null and store.is_open()):
		var ents := []
		if o.target_key != "":
			ents.append(o.target_key)
		store.add_episode({"t_start": o.t_start, "t_end": t, "place": _place_here(), "kind": o.type, "summary": summary,
			"valence": valence, "arousal": emotions.arousal, "importance": importance, "entities": ents})
	var st: Dictionary = _stats["outcomes"]
	var oc: Array = st.get_or_add(o.type, [0, 0, 0])
	oc[0] = int(oc[0]) + (1 if ok else 0)
	oc[1] = int(oc[1]) + (1 if o.status == Option.FAILED else 0)
	oc[2] = int(oc[2]) + (1 if o.status == Option.ABORTED else 0)
	_stats["reward_sum"] += r
	if current == o:
		current = null
	var step := o.current_step()
	option_finished.emit({"type": o.type, "label": o.label_fr, "status": o.status, "reason": o.fail_reason,
		"reward": r, "summary": summary, "duration": dur, "step": str(step.get("do", "")),
		"goal_dist": Vector2(self_pos().x - step["_goal"].x, self_pos().z - step["_goal"].z).length() if step.has("_goal") else -1.0,
		"stop": float(step.get("_stop", -1.0)), "eta": float(step.get("_eta", -1.0))})


func _episode_summary(o: Option) -> String:
	var ok := o.status == Option.DONE
	var lab := o.label_fr
	match o.type:
		"explore":
			return "J'ai exploré un coin que je ne connaissais pas." if ok else "J'ai voulu explorer, mais %s." % _fail_fr(o.fail_reason)
		"investigate":
			return "J'ai examiné de près %s." % lab.trim_prefix("examiner ") if ok else "J'ai voulu examiner quelque chose, mais %s." % _fail_fr(o.fail_reason)
		"interact", "eat":
			var res: Dictionary = o.results[o.results.size() - 1] if not o.results.is_empty() else {}
			var effect := _effect_text(res)
			if res.is_empty():
				return "J'ai voulu %s, mais %s." % [lab, _fail_fr(o.fail_reason)]
			return "J'ai essayé de %s : %s." % [lab, effect]
		"rest":
			return "Je me suis reposé un moment."
		"sleep":
			return "J'ai dormi."
		"go_place":
			return "Je suis allé %s." % lab.trim_prefix("aller ")
		"jump_onto":
			return ("J'ai réussi à %s !" % lab) if ok else "J'ai essayé de %s, mais je suis retombé à côté." % lab
		"social":
			return "Je suis venu te faire signe."
	return "J'ai flâné un peu."


func _effect_text(res: Dictionary) -> String:
	var f := str(res.get("fail", ""))
	if f != "":
		return "ça n'a pas marché (%s)" % f
	for e in res.get("events", []):
		if EVENT_TEXT.has(str(e)):
			return str(EVENT_TEXT[str(e)])
	var v: PackedFloat32Array = res.get("v", PackedFloat32Array())
	if v.size() > FX_TASTE:
		if v[FX_TASTE] > 0.3:
			return "c'était bon"
		if v[FX_TASTE] < -0.3:
			return "c'était mauvais"
		if v[FX_SMELL] > 0.3:
			return "ça sentait bon"
		if v[FX_SMELL] < -0.3:
			return "ça sentait mauvais"
		if v[FX_LIGHT] > 0.3:
			return "ça a fait de la lumière"
		if v[FX_SOUND] > 0.4:
			return "ça a fait du bruit"
	return "il ne s'est rien passé de spécial"


static func _fail_fr(reason: String) -> String:
	match reason:
		"", "interrompu":
			return "j'ai été interrompu"
		"trop long":
			return "c'était trop long"
		"pas de chemin":
			return "je n'ai pas trouvé de chemin"
	return reason


func _place_here() -> String:
	var p := beliefs.nearest_place(self_pos())
	if p.is_empty():
		return ""
	var pp: Vector3 = p["pos"]
	return place_label(p) if Vector2(pp.x - self_pos().x, pp.z - self_pos().z).length() < 6.0 else ""


## Options construites pour une requête du propriétaire.
func option_for_request(type: String) -> Option:
	match type:
		"come_here":
			var op := owner_point()
			var far := op != Vector3.INF and Vector2(op.x - self_pos().x, op.z - self_pos().z).length() > 4.0
			return Option.social(far, 3.0)
		"look":
			var o := Option.social(false)
			o.label_fr = "te regarder"
			return o
		"sleep":
			var nest := beliefs.nearest_place(self_pos(), "nid")
			return Option.sleep(nest["pos"] if not nest.is_empty() else Vector3.INF)
		"go_place":
			var pl := _place_named(str(_request_target.get("go_place", "")))
			if not pl.is_empty():
				var gp := Option.go_place(pl, "à " + place_label(pl))
				gp.interruptible = false   # demandé par le propriétaire : on y va vraiment
				return gp
			# Lieu nommé mais encore inconnu : je le cherche en explorant (honnête : je ne sais pas où c'est).
			if _is_water_word(str(_request_target.get("go_place", ""))):
				var fr := frontier_points(1)
				if not fr.is_empty():
					var so := Option.explore(fr[0]["pos"])
					so.label_fr = "chercher l'étang"
					so.feat["search_request"] = "go_place"
					return so
			return null
		"approach":
			var inst := _instance_named(str(_request_target.get("approach", "")))
			if inst.is_empty():
				return null
			var ao := Option.investigate(inst["key"], label_one(inst))
			ao.interruptible = false
			return ao
		"jump":
			var best := {}
			for inst in beliefs.known_instances(300.0):
				var pp: Vector3 = inst["pos"]
				if not inst["gone"] and semantic.climbable(int(inst["concept_id"])) > 0.0 and Vector2(pp.x - self_pos().x, pp.z - self_pos().z).length() < 12.0:
					best = inst
			return Option.jump_onto(best["key"], label_one(best)) if not best.is_empty() else null
		"eat":
			for inst in beliefs.known_instances(300.0):
				var cid := int(inst["concept_id"])
				if not inst["gone"] and cid >= 0 and semantic.count(cid, "eat") > 0 and semantic.mean_fx(cid, "eat", Semantic.NUTRITION) > 0.1:
					return Option.eat(inst["key"], label_one(inst))
			return null
		"play":
			for inst in beliefs.known_instances(300.0):
				if inst["gone"]:
					continue
				var pp: Vector3 = inst["pos"]
				if semantic.climbable(int(inst["concept_id"])) > 0.0 and Vector2(pp.x - self_pos().x, pp.z - self_pos().z).length() < 12.0:
					return Option.jump_onto(inst["key"], label_one(inst))
			var so := Option.social(false)
			so.label_fr = "jouer avec toi"
			so.steps.insert(so.steps.size() - 1, {"do": "gesture", "name": "happy_bounce", "s": 1.4})
			return so
	return null


## Lieu connu dont le nom (ou le genre : nid, eau…) apparaît dans `what` ; {} sinon.
func _place_named(what: String) -> Dictionary:
	var w := " %s " % DialogueUtil.fold(what)
	if w.strip_edges() == "":
		return {}
	for p in beliefs.places:
		var nm := DialogueUtil.fold(str(p.get("name", "")))
		var kind := DialogueUtil.fold(str(p.get("kind", "")))
		if (nm != "" and (w.contains(" %s " % nm) or nm.contains(w.strip_edges()))) or (kind != "" and w.contains(" %s " % kind)):
			return p
	if w.contains(" etang ") or w.contains(" mare ") or w.contains(" lac "):
		var wp := nearest_water(self_pos()) if knows_water() else Vector3.INF
		if wp != Vector3.INF:
			var me := self_pos()
			var back := Vector3(me.x - wp.x, 0.0, me.z - wp.z)
			if back.length() > 3.5:
				wp += back.normalized() * 2.2   # la rive, pas l'eau elle-même
			return {"id": -1, "name": "", "kind": "eau", "pos": wp}
	return {}


func _is_water_word(what: String) -> bool:
	var w := " %s " % DialogueUtil.fold(what)
	return w.contains(" etang ") or w.contains(" mare ") or w.contains(" lac ") or w.contains(" eau ")


## Objet connu (encore là) dont le nom appris apparaît dans `what` ; {} sinon.
func _instance_named(what: String) -> Dictionary:
	var w := " %s " % DialogueUtil.fold(what)
	if w.strip_edges() == "":
		return {}
	for inst in beliefs.known_instances(900.0):
		var cid := int(inst["concept_id"])
		var nm := DialogueUtil.fold(beliefs.concepts.name_of(cid)) if cid >= 0 else ""
		if not inst["gone"] and nm != "" and (w.contains(" %s " % nm) or w.contains(" %ss " % nm)):
			return inst
	return {}


## Reconstruit une option depuis sa description (pile d'intentions), si elle est encore valide.
func rebuild_option(d: Dictionary) -> Option:
	var key := str(d.get("target_key", ""))
	var inst := beliefs.instance(key) if key != "" else {}
	if key != "" and (inst.is_empty() or bool(inst.get("gone", false))):
		return null
	var pa: Array = d.get("pos", [])
	var pos := Vector3(float(pa[0]), float(pa[1]), float(pa[2])) if pa.size() == 3 else Vector3.INF
	var o: Option = null
	match str(d.get("type", "")):
		"explore":
			if pos == Vector3.INF or beliefs.map.is_known(pos):
				return null
			o = Option.explore(pos)
		"investigate":
			o = Option.investigate(key, label_one(inst))
		"interact":
			var held := held_key()
			var plan := decision._means_ends(self, str(d["verb"]), inst, held)
			if plan.is_empty():
				return null
			o = Option.interact(key, str(d["verb"]), label_one(inst), plan["pre"], plan.get("params", {}))
			o.region = LearningProgress.region_key(str(d["verb"]), int(inst.get("concept_id", -1)))
		"eat":
			o = Option.eat(key, label_one(inst))
		"jump_onto":
			o = Option.jump_onto(key, label_one(inst))
		"go_place":
			for p in beliefs.places:
				if int(p["id"]) == int(d.get("place_id", -1)):
					o = Option.go_place(p, "à " + place_label(p))
		_:
			return null
	if o == null:
		return null
	o.concept_id = int(d.get("concept_id", -1))
	var here := self_pos()
	var tp: Vector3 = inst["pos"] if not inst.is_empty() else pos
	o.feat = {"dist": Vector2(tp.x - here.x, tp.z - here.z).length() if tp != Vector3.INF else 0.0}
	return o


# --- Exécution des options : mouvements, gestes, sauts -----------------------------------------------

## Lance un trajet planifié sur la carte apprise. "" = parti, "near" = déjà arrivé, sinon raison.
func start_nav(o: Option, goal: Vector3, stop: float, pace: String) -> String:
	var here := self_pos()
	if Vector2(goal.x - here.x, goal.z - here.z).length() <= stop + 0.15:
		return "near"
	var path := plan_path(here, goal, stop)
	if path.is_empty():
		# La carte apprise ne connaît pas de passage (cellules heurtées tout autour, par exemple) :
		# on avance directement (évitement local du corps) d'au plus 4 m, puis on refera un plan.
		_stats["nav_direct"] += 1
		var to := goal - here
		to.y = 0.0
		var dist := to.length()
		var sub := goal if dist < 4.0 else here + to / dist * 4.0
		o.current_step()["_eta"] = 10.0
		start_direct(o, sub, stop if dist < 4.0 else 0.3)
		return ""
	var length := CognitiveMap.path_length(PackedVector3Array([here]) + path)
	var end := path[path.size() - 1]
	if length < 0.3 and Vector2(goal.x - end.x, goal.z - end.z).length() > stop + 0.6:
		# La carte ne permet pas d'approcher davantage : approche directe si c'est tout près.
		if Vector2(goal.x - here.x, goal.z - here.z).length() < 3.5:
			o.current_step()["_eta"] = 8.0
			o.current_step()["_direct"] = true
			start_direct(o, goal, stop)
			return ""
		return "pas de chemin"
	if pace == "walk":
		if emotions.get_level("excitement") > 0.55 and length > 5.0 and needs.energy > 0.4:
			pace = "run"
		elif emotions.get_level("sadness") > 0.55 or emotions.get_level("fatigue") > 0.75:
			pace = "sneak"
	var speed := {"walk": 1.1, "run": 2.4, "sneak": 0.6}.get(pace, 1.1) as float
	o.current_step()["_eta"] = length / speed * 2.5 + 6.0
	creature.follow_path(path, pace)
	return ""


## Dernière approche, directe (évitement local du corps), pour un objet au bord d'une zone solide.
func start_direct(_o: Option, goal: Vector3, stop: float) -> void:
	creature.go_to(goal, "walk", maxf(stop, 0.2))


## Chemin de la carte apprise, raccourci pour s'arrêter à `stop` mètres du but.
func plan_path(from: Vector3, to: Vector3, stop: float) -> PackedVector3Array:
	var path := beliefs.map.plan(from, to)
	if path.size() < 2:
		return path
	path.remove_at(0)
	var remaining := stop
	while path.size() >= 2 and remaining > 0.0:
		var a := path[path.size() - 2]
		var b := path[path.size() - 1]
		var l := Vector2(b.x - a.x, b.z - a.z).length()
		if l > remaining:
			path[path.size() - 1] = b + (a - b) * (remaining / l)
			remaining = 0.0
		else:
			remaining -= l
			path.remove_at(path.size() - 1)
	if path.size() == 1 and remaining > 0.0:
		var b2 := path[0]
		var l2 := Vector2(b2.x - from.x, b2.z - from.z).length()
		if l2 <= remaining:
			return PackedVector3Array([from])
		path[0] = b2 + (from - b2) * (remaining / l2)
	return path


## Lance un geste (coroutine du corps). "" = lancé, sinon raison.
func start_action(o: Option, st: Dictionary) -> String:
	if is_busy():
		return "occupé"
	var verb := str(st.get("verb", ""))
	var key := str(st.get("key", ""))
	var ent = null
	if key != "":
		ent = world.entity_by_key(key) if world != null and world.has_method("entity_by_key") else null
		if ent == null:
			return "disparu"
		# Pas de geste à l'aveugle : un objet à portée de main est toujours perçu (vu ou touché).
		var tinst := beliefs.instance(key)
		if not tinst.is_empty():
			if not bool(tinst.get("visible", false)):
				return "je ne le vois plus"
			var tp: Vector3 = tinst["pos"]
			var here := self_pos()
			if Vector2(tp.x - here.x, tp.z - here.z).length() > BODY_REACH + target_radius(key) + 0.1:
				return "trop loin"
	var subject := key
	if verb in ["drop", "throw", "fill"]:
		subject = held_key()
		if subject == "":
			return "rien en main"
	var params := {}
	if verb == "throw":
		var w := nearest_water(self_pos())
		if (st.get("params", {}) as Dictionary).get("toward_water", false) and w != Vector3.INF:
			var dir := Vector3(w.x - self_pos().x, 0.0, w.z - self_pos().z)
			if dir.length() > 0.05:
				params["dir"] = dir.normalized()
				creature.face_toward(w)
	var inst := beliefs.instance(subject)
	var ctx := context_vector()
	var pred := decision.predict(effects, inst, verb, ctx) if not inst.is_empty() else {}
	if subject != "":
		beliefs.set_focus(subject)
	_perform_async(o, verb, ent, params, subject, ctx, pred)
	return ""


func _perform_async(o: Option, verb: String, ent, params: Dictionary, subject: String, ctx: PackedFloat32Array, pred: Dictionary) -> void:
	_acting += 1
	var res: Dictionary = await creature.perform(verb, ent, params)
	_acting -= 1
	if not _ready_ok:
		return
	_learn_action(o, verb, subject, res, ctx, pred)
	if o != null:
		o.on_action_done(res)


## Apprentissage en ligne après chaque geste : expérience, échantillon du modèle d'effets
## (région verbe|concept), progrès d'apprentissage, connaissances sémantiques, émotions, journal.
func _learn_action(o: Option, verb: String, subject: String, res: Dictionary, ctx: PackedFloat32Array, pred: Dictionary) -> void:
	var t := now()
	var fail := str(res.get("fail", ""))
	var v: PackedFloat32Array = res.get("v", PackedFloat32Array())
	var events: Array = res.get("events", [])
	_stats["actions"] += 1
	if fail in MOTOR_FAILS or v.size() != WorldRules_FX_COUNT():
		_stats["motor_fails"] += 1
		if fail == "trop loin":
			_stats["too_far"] += 1
			_learn_too_far(subject)
		return
	if fail != "":
		_stats["world_fails"] += 1
	var inst := beliefs.instance(subject)
	if subject != "":
		beliefs.note_interaction(subject)
		_interacted[subject] = true
	var cid := int(inst.get("concept_id", -1))
	if cid >= 0:
		cid = beliefs.concepts.resolve(cid)
	var f: PackedFloat32Array = inst.get("features", PackedFloat32Array())
	if f.size() != Features.APPEARANCE_DIM:
		f = PackedFloat32Array()
		f.resize(Features.APPEARANCE_DIM)
	var x := Features.compose(f, verb, ctx)
	var region := LearningProgress.region_key(verb, cid)
	var err := effects.add_sample(x, v, region)
	_err_log.append(err)
	var lp := progress.record(region, err)
	semantic.record(cid, verb, v, events, fail)
	# Croyance sur le récipient tenu.
	if fail == "":
		match verb:
			"fill":
				container_full = true
			"pour", "drop", "throw", "pick_up":
				container_full = false
	# Besoins.
	if verb == "eat" and fail == "":
		needs.eat(maxf(v[FX_NUTRITION], 0.0))
		if v[FX_NUTRITION] > 0.2:
			_add_place("", "manger", self_pos())
	needs.stimulate(0.03 * lp - 0.004)
	# Émotions : surprise ← erreur de prédiction ; plaisirs et déplaisirs sensoriels.
	var label := label_one(inst) if not inst.is_empty() else "ça"
	var surprise := clampf((err - 0.015) * 8.0, 0.0, 1.0)
	if surprise > 0.05:
		var eff := emotions.impulse("surprise", surprise, "ce qu'a fait " + label, t)
		if eff > 0.3:
			_spontaneous("surprise")
	var sensory := maxf(v[FX_SMELL], 0.0) + maxf(v[FX_TASTE], 0.0)
	if sensory > 0.25:
		emotions.impulse("joy", 0.15 * sensory, "une bonne odeur ou un bon goût", t)
	if v[FX_TASTE] < -0.3 or v[FX_SMELL] < -0.4:
		emotions.impulse("sadness", 0.06, "un goût ou une odeur désagréable", t)
		_spontaneous("shake_head")
	if "ouch" in events:
		emotions.impulse("surprise", 0.3, "quelque chose de trop dur", t)
		personality.on_event("bad_surprise", t)
	if "fled" in events:
		emotions.impulse("curiosity", 0.2, "un être qui s'enfuit", t)
	if lp > 0.3:
		emotions.impulse("curiosity", 0.1 * lp, "comprendre quelque chose de nouveau", t)
	if o != null:
		o.feat["lp_sum"] = float(o.feat.get("lp_sum", 0.0)) + lp
		o.feat["max_err"] = maxf(float(o.feat.get("max_err", 0.0)), err)
		o.feat["sensory"] = float(o.feat.get("sensory", 0.0)) + sensory
	# Mémoire (file de MemoryStore : aucune écriture par image).
	if store != null and store.is_open():
		store.add_experience({"t": t, "verb": verb, "instance_key": subject, "concept_id": cid, "appearance": f,
			"context": ctx, "effects": v, "predicted": pred.get("mean", PackedFloat32Array()), "surprise": err,
			"reward": lp})
		if subject != "":
			store.upsert_instance({"key": subject, "concept_id": cid, "last_pos": inst.get("pos", Vector3.ZERO), "last_seen": t})
	# Premières fois, surprises, nouveaux faits.
	var fk := "%s|%d" % [verb, cid]
	if cid >= 0 and not _firsts.has(fk):
		_firsts[fk] = true
		var notable := ""
		for e in events:
			if str(e) in NOTABLE_EVENTS:
				notable = str(e)
				break
		if notable != "":
			if o != null:
				o.feat["firsts"] = int(o.feat.get("firsts", 0)) + 1
			_note(Journal.KIND_DISCOVERY, "J'ai essayé de %s %s pour la première fois : %s" % [Option.VERB_FR.get(verb, verb),
				label, EVENT_TEXT.get(notable, "")], 0.6)
	elif err > 0.08 and err > 3.0 * maxf(effects.error_ema, 0.01):
		_note(Journal.KIND_EMOTION, "Ça m'a surpris : quand j'ai voulu %s %s, %s" % [Option.VERB_FR.get(verb, verb), label,
			_effect_text(res)], 0.5)
	if cid >= 0:
		_check_facts(cid)


static func WorldRules_FX_COUNT() -> int:
	return 10


func _check_facts(cid: int) -> void:
	var known: Dictionary = _facts.get_or_add(cid, {})
	for fact in semantic.facts(cid, "{X}"):
		if known.has(fact):
			continue
		known[fact] = true
		var text := str(fact).replace("{X}", label_many(cid))
		_discoveries.append({"t": now(), "text": text})
		while _discoveries.size() > 12:
			_discoveries.pop_front()
		personality.on_event("discovery", now())
		emotions.impulse("joy", 0.15, "comprendre quelque chose", now())
		_note(Journal.KIND_LEARNED, "J'ai compris que " + text, 0.65)
		if store != null and store.is_open():
			store.upsert_concept({"id": cid, "name": beliefs.concepts.name_of(cid), "count": beliefs.concepts.count(cid),
				"prototype": beliefs.concepts.prototype(cid), "props_learned": known.keys()})


## Lance un saut « sur » une instance avec les paramètres proposés par JumpSkill.
func start_jump(o: Option, key: String) -> String:
	if is_busy():
		return "occupé"
	var inst := beliefs.instance(key)
	if inst.is_empty() or bool(inst.get("gone", false)):
		return "je ne le vois plus"
	var here := self_pos()
	var tp: Vector3 = inst["pos"]
	var dx := Vector2(tp.x - here.x, tp.z - here.z).length()
	if dx > 2.8:
		return "trop loin pour sauter"
	if dx < 0.25:
		return "trop près pour sauter"
	var cid := int(inst.get("concept_id", -1))
	var f: PackedFloat32Array = inst.get("features", PackedFloat32Array())
	var guess := 0.3
	if f.size() >= Features.APPEARANCE_DIM:
		guess = clampf(Features.denormalize_size(f[6]) * (0.45 if f[9] > 0.5 else 0.7), 0.1, 0.9)
	var h_rel := semantic.top_height(beliefs.concepts.resolve(cid) if cid >= 0 else -1, guess)
	# Contexte de JumpSkill : distance au bord proche (rayon estimé), pas au centre ; ainsi une
	# politique apprise sur une souche vaut pour une pierre plate plus large.
	var c := Vector2(maxf(dx - target_radius(key), 0.05), clampf(tp.y + h_rel - here.y, -0.5, 1.2))
	var a := jump_skill.propose(c, rng)
	var dir := Vector3(tp.x - here.x, 0.0, tp.z - here.z).normalized()
	_pending_jump = {"opt": o, "c": c, "a": a, "key": key, "cid": cid, "tp": tp, "t": now()}
	creature.jump(dir, clampf(a.x, 0.0, 1.0), clampf(a.y, 0.0, 1.0))
	return ""


func _on_jump_finished(result: Dictionary) -> void:
	if _pending_jump.is_empty():
		return
	var pj := _pending_jump
	_pending_jump = {}
	var o: Option = pj["opt"]
	if str(result.get("fail", "")) != "":
		if o != null:
			o.on_jump_finished(result)
		return
	var t := now()
	var key := str(pj["key"])
	var success := str(result.get("landed_on", "")) == key
	var tp: Vector3 = pj["tp"]
	var end: Vector3 = result.get("end", self_pos())
	var c: Vector2 = pj["c"]
	var a: Vector2 = pj["a"]
	var miss := Vector2(end.x - tp.x, end.z - tp.z).length()
	var reward := 1.0 if success else clampf(1.0 - miss / maxf(c.x, 0.5), 0.0, 1.0) * 0.5
	var rate_before := jump_skill.success_rate(15)
	jump_skill.record(c, a, reward, success)
	var cid := int(pj["cid"])
	if success and cid >= 0:
		semantic.record_height(beliefs.concepts.resolve(cid), end.y - tp.y)
	_stats["jumps"] += 1
	if success:
		_stats["jump_success"] += 1
	if store != null and store.is_open():
		store.add_skill_attempt("jump_onto", {"dx": c.x, "dy": c.y}, {"power": a.x, "lift": a.y},
			{"landed_on": str(result.get("landed_on", "")), "height_gain": float(result.get("height_gain", 0.0)),
			"fell": bool(result.get("fell", false))}, success, t)
		if jump_skill.trial_count() % 10 == 0:
			store.update_skill("jump_onto", jump_skill.to_dict(), jump_skill.trial_count(), jump_skill.n_success)
	if o != null:
		o.feat["skill_sum"] = float(o.feat.get("skill_sum", 0.0)) + reward + maxf(jump_skill.success_rate(15) - rate_before, 0.0) * 3.0
	var inst := beliefs.instance(key)
	var label := label_one(inst) if not inst.is_empty() else "ça"
	if success:
		emotions.impulse("joy", 0.3, "réussir un saut", t)
		personality.on_event("jump_success", t)
		_spontaneous("happy_bounce")
		if jump_skill.n_success == 1:
			_note(Journal.KIND_SKILL, "J'ai réussi mon premier saut sur %s !" % label, 0.8)
		elif jump_skill.trial_count() >= 10 and rate_before < 0.5 and jump_skill.success_rate(15) >= 0.5:
			_note(Journal.KIND_SKILL, "Je saute de mieux en mieux : je réussis maintenant plus d'un saut sur deux", 0.7)
	else:
		emotions.impulse("frustration", 0.1, "rater un saut", t)
		personality.on_event("jump_fail", t)
	if o != null:
		o.on_jump_finished(result)


func _on_arrived(ok: bool, why: String) -> void:
	if current != null:
		current.on_arrived(ok, why)


func begin_sleep() -> void:
	_sleeping = true
	_sleep_t = now()
	_wake_request = false
	creature.sleep()
	_add_place("mon nid", "nid", self_pos())


func end_sleep() -> void:
	if not _sleeping:
		return
	_sleeping = false
	_wake_request = false
	creature.wake_up()
	var slept := now() - _sleep_t
	if slept > 600.0:
		personality.on_event("rested", now())
		_note(Journal.KIND_REST, "J'ai bien dormi", 0.4)


func _add_place(name: String, kind: String, p: Vector3) -> void:
	var before := beliefs.places.size()
	var pl := beliefs.add_place(name, kind, p)
	if beliefs.places.size() > before and store != null and store.is_open():
		pl["db_id"] = store.add_place({"name": name, "pos": p, "kind": kind, "valence": float(pl.get("valence", 0.0))})
	elif pl.has("db_id") and store != null and store.is_open():
		store.visit_place(int(pl["db_id"]))


# --- Besoins, émotions, événements ------------------------------------------------------------------

func _tick_affect(dt: float) -> void:
	var t := now()
	var here := self_pos()
	var nest := beliefs.nearest_place(here, "nid")
	var cosy := false
	if not nest.is_empty():
		var np: Vector3 = nest["pos"]
		cosy = Vector2(np.x - here.x, np.z - here.z).length() < 3.0
	needs.tick(dt, {"pose": str(proprio.get("pose", "stand")), "wet": float(proprio.get("wet", 0.0)), "cosy": cosy})
	emotions.update_baselines(personality.traits, needs, night())
	emotions.tick(dt)
	if creature != null and "mood" in creature:
		creature.mood = emotions.mood()
	# Gestes spontanés (rares, jamais pendant un geste ou un saut).
	if t - _last_gesture_t > GESTURE_COOLDOWN * 4.0 and not is_busy() and not _sleeping:
		if emotions.get_level("fatigue") > 0.7 and rng.randf() < 0.05:
			_spontaneous("yawn")
		elif float(proprio.get("wet", 0.0)) > 0.5 and rng.randf() < 0.05:
			_spontaneous("shiver")


func _spontaneous(gesture: String) -> void:
	var t := now()
	if t - _last_gesture_t < GESTURE_COOLDOWN or _sleeping or creature == null:
		return
	if creature.is_acting() or creature.get_pose() == "jump":
		return
	_last_gesture_t = t
	creature.play_gesture(gesture)


func _consume_events() -> void:
	var t := now()
	var evs := beliefs.events_after(_last_event_id)
	for e in evs:
		_last_event_id = maxi(_last_event_id, int(e["id"]))
		var sal := float(e.get("salience", 0.0))
		var data: Dictionary = e.get("data", {})
		match str(e["type"]):
			"new_thing":
				emotions.impulse("curiosity", 0.25 * sal, "quelque chose de nouveau", t)
				emotions.impulse("excitement", 0.1 * sal, "quelque chose de nouveau", t)
				_salience = maxf(_salience, sal)
				if data.get("new_concept", false):
					var inst := beliefs.instance(str(e["key"]))
					if not inst.is_empty():
						_moments.append({"t": t, "text": "J'ai vu pour la première fois " + label_one(inst).replace("cette ", "une ").replace("cet ", "un ").replace("ce ", "un ")})
			"changed":
				emotions.impulse("curiosity", 0.2, "un changement", t)
				_salience = maxf(_salience, sal * 0.8)
			"moved", "missing":
				emotions.impulse("curiosity", 0.08, "un objet déplacé", t)
			"sound", "splash":
				emotions.impulse("surprise", 0.4 * sal, "un bruit", t)
				_salience = maxf(_salience, sal * 0.8)
			"fled":
				emotions.impulse("surprise", 0.3, "un être qui s'enfuit", t)
				emotions.impulse("curiosity", 0.2, "un être qui s'enfuit", t)
				_salience = maxf(_salience, sal)
			"bumped":
				emotions.impulse("surprise", 0.15, "je me suis cogné", t)
			"blocked":
				emotions.impulse("frustration", 0.08, "un obstacle", t)
			"fell_in_water":
				emotions.impulse("surprise", 0.6, "tomber dans l'eau", t)
				emotions.impulse("sadness", 0.1, "tomber dans l'eau", t)
				personality.on_event("fell_in_water", t)
				_add_place("", "eau", self_pos())
				_spontaneous("shiver")
				_note(Journal.KIND_EMOTION, "Je suis tombé dans l'eau ! C'était froid", 0.6)
				_salience = maxf(_salience, 0.9)
	while _moments.size() > 12:
		_moments.pop_front()
	if _salience >= SALIENT:
		_decide_now = true


## Bords d'eau vus : balayage amorti de la carte apprise (cellules connues avec de l'eau et au
## moins une voisine sèche).
func _scan_water(count: int) -> void:
	var map := beliefs.map
	var flags := map.flags
	var water := map.water
	var n := CognitiveMap.N
	var total := CognitiveMap.CELLS
	for k in count:
		var i := (_water_scan + k) % total
		if flags[i] & CognitiveMap.F_KNOWN and water[i] > 0.05:
			var x := i % n
			var z := i / n
			var shore := false
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var xx: int = x + d.x
				var zz: int = z + d.y
				if xx < 0 or zz < 0 or xx >= n or zz >= n:
					continue
				var j := zz * n + xx
				if flags[j] & CognitiveMap.F_KNOWN and water[j] < 0.03:
					shore = true
					break
			if shore:
				_water[i] = true
			else:
				_water.erase(i)
		elif _water.has(i):
			_water.erase(i)
	_water_scan = (_water_scan + count) % total


func _maybe_train() -> void:
	if effects.is_training():
		return
	if effects.samples_seen - _last_train_samples < 2:
		return
	_last_train_samples = effects.samples_seen
	if effects.train_async(TRAIN_STEPS):
		_stats["trainings"] += 1


func _metrics() -> void:
	if store == null or not store.is_open():
		return
	var t := now()
	if effects.error_ema >= 0.0:
		store.add_metric("effect_error", effects.error_ema, t)
	store.add_metric("known_fraction", beliefs.map.known_fraction(), t)
	store.add_metric("concepts", float(beliefs.concepts.size()), t)
	store.add_metric("jump_success", jump_skill.success_rate(15), t)
	store.add_metric("valence", emotions.valence, t)
	store.add_metric("decisions", float(_stats["decisions"]), t)
	store.add_metric("mind_ms", mean_frame_ms(), t)
	if journal != null:
		journal.flush()


# --- Dialogue ------------------------------------------------------------------------------------------

## Message du propriétaire (déjà analysé par la NLU). Renvoie ce que l'esprit en a fait :
## {request, taught: {ok, name, concept_id, label}, owner_name}.
func on_owner_message(text: String, intent: Dictionary) -> Dictionary:
	var t := now()
	_last_owner_msg_t = t
	var r := social.on_message(text, intent, t)
	var out := {"request": str(r["request"]), "owner_name": str(r["owner_name"])}
	needs.social_contact(float(r["sentiment"]))
	if float(r["joy"]) > 0.0:
		emotions.impulse("joy", float(r["joy"]), "ton message" if float(r["sentiment"]) <= 0.3 else "un compliment", t)
	if float(r["sadness"]) > 0.0:
		emotions.impulse("sadness", float(r["sadness"]), "un reproche", t)
	if float(r["excitement"]) > 0.0:
		emotions.impulse("excitement", float(r["excitement"]), "ton message", t)
	emotions.impulse("attachment", float(r["attachment"]), "tes mots", t)
	var it := str(intent.get("intent", ""))
	if it in ["praise", "scold", "affection"]:
		personality.on_event(it, t)
	if out["owner_name"] != "":
		if store != null and store.is_open():
			store.social_set("owner_name", out["owner_name"])
		_note(Journal.KIND_OWNER, "Tu m'as dit que tu t'appelles %s" % out["owner_name"], 0.8)
	if str(r["teach_name"]) != "":
		out["taught"] = _teach_name(str(r["teach_name"]), str((intent.get("slots", {}) as Dictionary).get("article", "")))
	if out["request"] != "":
		# Demande avec une cible (lieu, objet) : l'esprit dit honnêtement s'il peut la faire.
		_request_target[out["request"]] = str((intent.get("slots", {}) as Dictionary).get("target", ""))
		var ro := option_for_request(out["request"])
		out["request_ok"] = ro != null
		out["request_search"] = ro != null and ro.feat.has("search_request")
		if not out["request_ok"]:
			social.complete_request(out["request"])
			out["request_why"] = {"go_place": "tu ne connais pas cet endroit", "approach": "tu ne vois pas de quoi il parle",
				"jump": "tu ne vois rien où grimper ici", "eat": "tu ne sais pas encore ce qui se mange ici"}.get(out["request"], "tu ne sais pas encore")
	if out["request"] != "" and out.get("request_ok", true):
		if _sleeping and out["request"] != "sleep":
			_wake_request = true
		_decide_now = true
		_salience = maxf(_salience, 0.8)
	elif _sleeping and it == "greeting":
		_wake_request = true
	if it == "teach_place":
		out["taught_place"] = _teach_place(str((intent.get("slots", {}) as Dictionary).get("name", "")))
	return out


## « Ici, c'est la clairière » : nomme le lieu connu le plus proche (à moins de 8 m).
func _teach_place(name: String) -> bool:
	var p := beliefs.nearest_place(self_pos())
	if name == "" or p.is_empty():
		return false
	var pp: Vector3 = p["pos"]
	if Vector2(pp.x - self_pos().x, pp.z - self_pos().z).length() > 8.0:
		return false
	p["name"] = name.left(40)
	_note(Journal.KIND_PLACE, "Tu m'as dit que cet endroit s'appelle « %s »" % p["name"], 0.6)
	return true


## Moment noté par un autre module (ex. le dialogue : mot appris, progrès de langage).
const WONDER_GAP := 60.0         ## s entre deux questions spontanées
const WONDER_OPEN := 150.0       ## s : une question reste « ouverte » (la réponse l'enseigne)


## Question ouverte : "object" ou "owner_name" si Lumi attend une réponse, sinon "".
func open_question() -> String:
	if _asked.is_empty() or now() - float(_asked["t"]) > WONDER_OPEN:
		return ""
	return str(_asked["kind"])


## Curiosité sociale : quand Lumi voit de près une chose qu'elle ne sait pas nommer, ou ne connaît
## pas encore ton prénom, elle te le demande d'elle-même (une question à la fois, espacées).
func _maybe_wonder() -> void:
	var t := now()
	if _sleeping or t - _last_wonder_t < WONDER_GAP or t - _last_owner_msg_t < 12.0 or open_question() != "":
		return
	if t - _born_t > 20.0 and social.owner_name == "" and not _wondered.has(-7):
		_wondered[-7] = true
		_ask("owner_name", "", "", -1)
		return
	var best := {}
	var bd := 9.0
	for inst in beliefs.visible_instances():
		var cid := int(inst.get("concept_id", -1))
		if cid < 0 or bool(inst.get("gone", false)) or _wondered.has(beliefs.concepts.resolve(cid)):
			continue
		if beliefs.concepts.name_of(beliefs.concepts.resolve(cid)) != "" or int(inst.get("seen_count", 0)) < 2:
			continue
		var pp: Vector3 = inst["pos"]
		var d := Vector2(pp.x - self_pos().x, pp.z - self_pos().z).length()
		if d < bd and float(inst.get("novelty", 0.0)) > 0.15:
			bd = d
			best = inst
	if not best.is_empty():
		var cid2 := beliefs.concepts.resolve(int(best["concept_id"]))
		_wondered[cid2] = true
		beliefs.set_focus(str(best["key"]))
		_ask("object", str(best["key"]), label_one(best), cid2)


func _ask(kind: String, key: String, label: String, cid: int) -> void:
	_last_wonder_t = now()
	_asked = {"kind": kind, "key": key, "t": now()}
	wonder.emit({"kind": kind, "key": key, "label": label, "concept_id": cid})


func note_moment(kind: String, text: String, importance := 0.5) -> void:
	_note(kind, text, importance)


func _teach_name(name: String, article: String) -> Dictionary:
	var key := held_key()
	if key == "" and beliefs.focus_key != "" and now() - beliefs.focus_time <= FOCUS_WINDOW:
		key = beliefs.focus_key
	if key == "" and open_question() == "object":
		key = str(_asked["key"])   # tu réponds à ma question : « une pomme »
	if open_question() == "object":
		_asked = {}
	var inst := beliefs.instance(key) if key != "" else {}
	var cid := int(inst.get("concept_id", -1))
	if inst.is_empty() or cid < 0:
		return {"ok": false, "name": name, "reason": "je ne sais pas de quoi tu parles"}
	cid = beliefs.concepts.resolve(cid)
	if not beliefs.concepts.set_name(cid, name):
		return {"ok": false, "name": name, "reason": "je n'ai pas compris"}
	var a := article.to_lower()
	if a in ["une", "la"]:
		_name_gender[cid] = "f"
	elif a in ["un", "le"]:
		_name_gender[cid] = "m"
	emotions.impulse("joy", 0.2, "apprendre un mot", now())
	if store != null and store.is_open():
		store.upsert_concept({"id": cid, "name": name, "prototype": beliefs.concepts.prototype(cid), "count": beliefs.concepts.count(cid)})
		store.set_concept_name(cid, name)
	_note(Journal.KIND_LEARNED, "Tu m'as appris un nouveau mot : « %s »" % name, 0.7)
	return {"ok": true, "name": name, "concept_id": cid, "label": label_many(cid)}


## État pour le dialogue et le panneau d'étude.
func get_snapshot() -> Dictionary:
	var t := now()
	var dom := []
	for d in emotions.dominant(3, t):
		dom.append({"emotion": d[0], "name_fr": Emotions.NAMES_FR[d[0]], "level": snappedf(float(d[1]), 0.01), "cause": d[2]})
	var act := {}
	if current != null and current.is_running():
		act = {"type": current.type, "label_fr": current.label_fr, "reason": current.reason, "verb": current.verb,
			"target_key": current.target_key}
		var inst := beliefs.instance(current.target_key)
		if not inst.is_empty():
			act["target_name"] = label_one(inst)
	var goals := []
	if current != null and current.is_running():
		goals.append(current.label_fr)
	for d in decision.stack:
		goals.append(str(d.get("label_fr", "")))
	var names := []
	var knowledge := {}
	for cid in beliefs.concepts.concept_ids():
		var nm := beliefs.concepts.name_of(cid)
		if nm != "":
			names.append(nm)
		var fs := semantic.facts(cid, label_many(cid), 4)
		if not fs.is_empty() and knowledge.size() < 16:
			knowledge[label_many(cid)] = fs
	var holding := held_key()
	var recent := []
	for m in _moments.slice(maxi(0, _moments.size() - 3)):
		recent.append(m["text"])
	var disc := []
	for d2 in _discoveries.slice(maxi(0, _discoveries.size() - 5)):
		disc.append(d2["text"])
	return {"emotions": emotions.as_dict(), "valence": snappedf(emotions.valence, 0.01), "arousal": snappedf(emotions.arousal, 0.01),
		"dominant": dom, "needs": needs.as_dict(), "pose": str(proprio.get("pose", "stand")), "sleeping": _sleeping,
		"activity": act if not act.is_empty() else "idle", "reason": act.get("reason", ""),
		"place": _place_here(), "hour": snappedf(hours(), 0.01),
		"age_days": float(_clock.call("age_days")) if _clock != null and _clock.has_method("age_days") else 0.0,
		"goals": goals, "recent_events": recent, "recent_discoveries": disc, "known_names": names,
		"knowledge": knowledge, "owner_name": social.owner_name, "social": social.as_dict(),
		"traits": personality.as_dict(), "holding": label_one(beliefs.instance(holding)) if holding != "" else "",
		"focus": label_one(beliefs.instance(beliefs.focus_key)) if beliefs.focus_key != "" and not beliefs.instance(beliefs.focus_key).is_empty() else "",
		"jump_success": snappedf(jump_skill.success_rate(15), 0.01), "known_fraction": snappedf(beliefs.map.known_fraction(), 0.001)}


# --- Persistance ----------------------------------------------------------------------------------

## full = faux : sans les croyances (instances vues, carte, concepts), la partie la plus coûteuse ;
## Persistence les range dans un instantané séparé (BELIEFS_SNAPSHOT), écrit moins souvent.
func to_save(full := true) -> Dictionary:
	var stack := decision.stack.duplicate(true)
	if current != null and current.is_running() and current.resumable:
		var d := current.describe()
		d["expires"] = now() + Decision.INTENTION_TTL
		d["pushed"] = now()
		stack.append(d)
	var dec := decision.to_dict()
	dec["stack"] = stack
	var gender := {}
	for k in _name_gender:
		gender[str(k)] = _name_gender[k]
	var d := {"format": FORMAT, "version": VERSION, "needs": needs.to_dict(), "emotions": emotions.to_dict(),
		"personality": personality.to_dict(), "social": social.to_dict(), "rewards": rewards.to_dict(),
		"semantic": semantic.to_dict(), "decision": dec, "effects": effects.to_dict(true),
		"progress": progress.to_dict(), "jump": jump_skill.to_dict(), "container_full": container_full,
		"firsts": _firsts.keys(), "gender": gender, "discoveries": _discoveries.duplicate(true)}
	if full:
		d["beliefs"] = beliefs.to_dict()
	return d


func from_save(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	needs.from_dict(d.get("needs", {}))
	emotions.from_dict(d.get("emotions", {}))
	personality.from_dict(d.get("personality", {}))
	social.from_dict(d.get("social", {}))
	rewards.from_dict(d.get("rewards", {}))
	semantic.from_dict(d.get("semantic", {}))
	decision.from_dict(d.get("decision", {}))
	beliefs.from_dict(d.get("beliefs", {}))
	var em: Variant = EffectModel.from_dict(d.get("effects", {}))
	if em != null:
		effects.cancel()
		effects = em
	var pr: Variant = LearningProgress.from_dict(d.get("progress", {}))
	if pr != null:
		progress = pr
	var js: Variant = JumpSkill.from_dict(d.get("jump", {}))
	if js != null:
		jump_skill = js
	container_full = bool(d.get("container_full", false))
	_firsts.clear()
	for k in d.get("firsts", []):
		_firsts[str(k)] = true
	_name_gender.clear()
	var g: Dictionary = d.get("gender", {})
	for k in g:
		_name_gender[int(k)] = str(g[k])
	var disc: Variant = d.get("discoveries", [])
	_discoveries = (disc as Array).duplicate(true) if disc is Array else []
	_facts.clear()
	for cid in semantic.data:
		var known := {}
		for f in semantic.facts(int(cid), "{X}", 32):
			known[f] = true
		_facts[cid] = known
	current = null
	_last_event_id = beliefs.last_event_id()
	_water.clear()
	_water_scan = 0
	_scan_water(CognitiveMap.CELLS)
	decision.clear_cache()
	return true


func save_to_store() -> bool:
	if store == null or not store.is_open():
		return false
	var ok := store.save_snapshot(SNAPSHOT_NAME, to_save())
	store.flush()
	return ok


func load_from_store() -> bool:
	if store == null or not store.is_open():
		return false
	var d := store.load_snapshot(SNAPSHOT_NAME)
	if not d.is_empty() and not d.has("beliefs"):
		var b := store.load_snapshot(BELIEFS_SNAPSHOT)
		if not b.is_empty():
			d["beliefs"] = b
	return not d.is_empty() and from_save(d)


## Habitudes reconstruites depuis la mémoire épisodique (première vie avec une base existante).
func _habits_from_episodes() -> void:
	for ep in store.recent_episodes(400):
		if str(ep.get("kind", "")) in Option.TYPES:
			decision.note_habit(str(ep["kind"]), fposmod(float(ep.get("t_start", 0.0)), 86400.0) / 3600.0)


# --- Statistiques ------------------------------------------------------------------------------------

func _reset_stats() -> void:
	_stats = {"decisions": 0, "evaluations": 0, "switches": 0, "interruptions": 0, "options_started": 0,
		"by_type": {}, "outcomes": {}, "actions": 0, "motor_fails": 0, "world_fails": 0, "jumps": 0, "jump_success": 0,
		"too_far": 0, "distance": 0.0, "reward_sum": 0.0, "model_updates": 0, "trainings": 0, "nav_direct": 0}
	for k in ["frame", "perception", "decision", "generate", "frontier"]:
		_stats[k + "_us"] = 0
		_stats[k + "_n"] = 0
		_stats[k + "_max_us"] = 0


func mean_frame_ms() -> float:
	return float(_stats["frame_us"]) / maxf(float(_stats["frame_n"]), 1.0) / 1000.0


## Statistiques internes : décisions, types d'options, réussites, erreurs de prédiction, temps.
func stats() -> Dictionary:
	var out := _stats.duplicate(true)
	out["mean_frame_ms"] = mean_frame_ms()
	out["max_frame_ms"] = float(_stats["frame_max_us"]) / 1000.0
	out["mean_perception_ms"] = float(_stats["perception_us"]) / maxf(float(_stats["perception_n"]), 1.0) / 1000.0
	out["mean_decision_ms"] = float(_stats["decision_us"]) / maxf(float(_stats["decision_n"]), 1.0) / 1000.0
	out["max_decision_ms"] = float(_stats["decision_max_us"]) / 1000.0
	for k in ["generate", "frontier"]:
		out["mean_%s_ms" % k] = float(_stats[k + "_us"]) / maxf(float(_stats[k + "_n"]), 1.0) / 1000.0
		out["max_%s_ms" % k] = float(_stats[k + "_max_us"]) / 1000.0
	out["types"] = (_stats["by_type"] as Dictionary).size()
	out["interacted"] = _interacted.size()
	out["errors"] = _err_log.duplicate()
	out["effect_error_ema"] = effects.error_ema
	out["concepts"] = beliefs.concepts.size()
	out["known_fraction"] = beliefs.map.known_fraction()
	out["jump_rate"] = jump_skill.success_rate(15)
	out["cache"] = [decision.cache_hits, decision.cache_misses]
	return out


# --- Outils ----------------------------------------------------------------------------------------------

func _note(kind: String, text: String, importance: float) -> void:
	_moments.append({"t": now(), "text": text})
	if journal != null:
		journal.note_moment(kind, text, importance, now())
	moment.emit(kind, text)


func _log(level: String, msg: String) -> void:
	var l := _autoload("Log")
	if l != null and l.has_method(level):
		l.call(level, "esprit", msg)


static func _autoload(name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(name) if tree and tree.root else null
