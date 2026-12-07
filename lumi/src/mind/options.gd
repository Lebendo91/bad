class_name Option
extends RefCounted
## Option = comportement étendu dans le temps : une machine à étapes (naviguer → agir → observer).
## Les préconditions sont des préconditions de CORPS (mains libres, objet tenu, eau connue,
## récipient plein), jamais un objet nommé. Les fabriques statiques construisent les étapes ;
## les sous-buts par moyens-fins (prendre un récipient appris, aller à l'eau connue, remplir…)
## sont composés par Decision à partir des connaissances apprises.
##
## Exécution : update(m, dt) où m est l'esprit (Mind, non typé) qui possède le corps et
## l'apprentissage : m.start_nav(), m.start_action(), m.start_jump() lancent les mouvements et
## rappellent on_arrived(), on_action_done(), on_jump_finished(). L'option n'accède jamais au monde.

enum { RUNNING, DONE, FAILED, ABORTED }
enum { _STAY, _NEXT, _FAIL }

const TYPES := ["explore", "investigate", "interact", "eat", "rest", "sleep", "go_place", "jump_onto",
	"social", "idle"]
const TYPES_FR := {"explore": "explorer", "investigate": "examiner", "interact": "expérimenter",
	"eat": "manger", "rest": "me reposer", "sleep": "dormir", "go_place": "aller dans un endroit",
	"jump_onto": "sauter sur quelque chose", "social": "venir vers toi", "idle": "flâner"}
## Infinitifs (même table que WorldRules.VERB_FR, recopiée pour ne pas dépendre du monde).
const VERB_FR := {"look": "regarder", "sniff": "renifler", "touch": "toucher", "push": "pousser",
	"pick_up": "prendre", "drop": "poser", "throw": "lancer", "eat": "goûter", "shake": "secouer",
	"sit_on": "m'asseoir sur", "jump_into": "sauter dans", "fill": "remplir", "pour": "verser de l'eau sur"}
const PLAY_VERBS := ["throw", "push", "shake", "jump_into", "sit_on"]
const NAV_RETRIES := 2
const MOTOR_FAILS := ["trop loin", "occupé", "absent", "pas de cible", "disparu", "rien en main", "geste bloqué"]
const ACT_TIMEOUT := 9.0
const JUMP_TIMEOUT := 5.0

var type := "idle"
var label_fr := ""             ## activité à l'infinitif (« examiner cette chose rouge »)
var reason := ""               ## raison du choix, en français simple
var target_key := ""
var verb := ""
var concept_id := -1
var region := ""               ## « verbe|concept » (LearningProgress)
var pos := Vector3.INF         ## destination (frontière, lieu)
var place_id := -1
var request := ""              ## requête du propriétaire que l'option satisfait
var steps: Array = []          ## [{do: "nav"|"act"|"jump"|"observe"|"look_around"|"gesture"|"wait"|"face_owner"|"rest"|"sleep", …}]
var step_i := 0
var status := RUNNING
var fail_reason := ""
var t_start := 0.0
var t_end := 0.0
var max_duration := 90.0
var interruptible := true
var resumable := true
var resumed := false
var feat := {}                 ## caractéristiques pour l'utilité : dist, novelty, disagreement, interest, pred…
var utility := 0.0
var parts := {}                ## décomposition de l'utilité (raison)
var phi := PackedFloat32Array()
var needs_start := {}
var results: Array = []        ## résultats des actions de l'option (un par geste)
var jumps: Array = []          ## résultats des sauts
var _started := false
var _waiting := false
var _deadline := 0.0
var _step_t := 0.0
var _arrival := {}
var _act_result := {}
var _jump_result := {}
var _look_t := 0.0


# --- Fabriques -------------------------------------------------------------------------------------

static func make(p_type: String, p_label: String) -> Option:
	var o := Option.new()
	o.type = p_type
	o.label_fr = p_label
	return o


static func explore(frontier: Vector3) -> Option:
	var o := make("explore", "explorer un coin que je ne connais pas")
	o.pos = frontier
	o.steps = [{"do": "nav", "pos": frontier, "stop": 1.0, "pace": "walk"}, {"do": "look_around", "s": 2.5}]
	o.max_duration = 75.0
	return o


static func investigate(key: String, label: String) -> Option:
	var o := make("investigate", "examiner " + label)
	o.target_key = key
	o.steps = [{"do": "nav", "key": key, "stop": 0.3, "pace": "walk"}, {"do": "act", "verb": "look", "key": key, "experiment": true},
		{"do": "act", "verb": "sniff", "key": key, "optional": true}]
	o.max_duration = 60.0
	return o


## Expérimentation : `pre` = étapes de sous-buts (moyens-fins) déjà composées par Decision.
static func interact(key: String, p_verb: String, label: String, pre: Array = [], params := {}) -> Option:
	var o := make("interact", "%s %s" % [VERB_FR.get(p_verb, p_verb), label])
	o.target_key = key
	o.verb = p_verb
	o.steps = pre.duplicate(true)
	var act_key := key if not p_verb in ["drop", "throw", "fill"] else ""
	if act_key != "" and (o.steps.is_empty() or str(o.steps[o.steps.size() - 1].get("do", "")) != "nav"):
		o.steps.append({"do": "nav", "key": key, "stop": 0.3, "pace": "walk"})
	o.steps.append({"do": "act", "verb": p_verb, "key": act_key, "params": params, "experiment": true})
	o.steps.append({"do": "observe", "key": key, "s": 1.2})
	o.max_duration = 120.0
	return o


static func eat(key: String, label: String) -> Option:
	var o := make("eat", "manger " + label)
	o.target_key = key
	o.verb = "eat"
	o.steps = [{"do": "nav", "key": key, "stop": 0.3, "pace": "walk"}, {"do": "act", "verb": "eat", "key": key},
		{"do": "wait", "s": 1.0}]
	o.max_duration = 70.0
	return o


static func rest(p: Vector3, seat_key := "", seconds := 25.0) -> Option:
	var o := make("rest", "me reposer un peu")
	o.pos = p
	if seat_key != "":
		o.target_key = seat_key
		o.steps = [{"do": "nav", "key": seat_key, "stop": 0.3, "pace": "walk"},
			{"do": "act", "verb": "sit_on", "key": seat_key, "optional": true}, {"do": "rest", "s": seconds, "pose": "keep"}]
	else:
		if p != Vector3.INF:
			o.steps.append({"do": "nav", "pos": p, "stop": 1.0, "pace": "walk"})
		o.steps.append({"do": "rest", "s": seconds, "pose": "sit"})
	o.max_duration = seconds + 60.0
	return o


static func sleep(p: Vector3, until := 0.97, max_s := 7200.0) -> Option:
	var o := make("sleep", "dormir")
	o.pos = p
	if p != Vector3.INF:
		o.steps.append({"do": "nav", "pos": p, "stop": 0.8, "pace": "walk"})
	o.steps.append({"do": "sleep", "until": until, "max_s": max_s})
	o.max_duration = max_s + 120.0
	o.interruptible = false
	o.resumable = false
	return o


static func go_place(place: Dictionary, label: String) -> Option:
	var o := make("go_place", "aller " + label)
	o.pos = place.get("pos", Vector3.INF)
	o.place_id = int(place.get("id", -1))
	o.steps = [{"do": "nav", "pos": o.pos, "stop": 1.5, "pace": "walk"}, {"do": "look_around", "s": 3.0}]
	o.max_duration = 90.0
	return o


static func jump_onto(key: String, label: String) -> Option:
	var o := make("jump_onto", "sauter sur " + label)
	o.target_key = key
	o.steps = [{"do": "nav", "key": key, "stop": 1.1, "pace": "walk"}, {"do": "observe", "key": key, "s": 0.6},
		{"do": "jump", "key": key}, {"do": "wait", "s": 1.2}]
	o.max_duration = 50.0
	return o


## Le propriétaire est « hors du monde » : on s'approche de la caméra jusqu'à `stop` mètres
## (elle suit Lumi), puis on la regarde et on fait signe.
static func social(approach: bool, stop := 4.0) -> Option:
	var o := make("social", "venir vers toi" if approach else "te faire signe")
	if approach:
		o.steps.append({"do": "nav", "owner": true, "stop": stop, "pace": "walk"})
	o.steps.append({"do": "face_owner", "s": 1.5})
	o.steps.append({"do": "gesture", "name": "wave", "s": 1.6})
	o.steps.append({"do": "face_owner", "s": 2.0})
	o.max_duration = 45.0
	o.resumable = false
	return o


static func idle(gesture: String) -> Option:
	var o := make("idle", "flâner")
	o.resumable = false
	match gesture:
		"sit":
			o.steps = [{"do": "rest", "s": 6.0, "pose": "sit"}]
		"look_around":
			o.steps = [{"do": "look_around", "s": 4.0}]
		_:
			o.steps = [{"do": "gesture", "name": gesture, "s": 2.2}, {"do": "look_around", "s": 2.0}]
	o.max_duration = 20.0
	return o


# --- Identité et description ---------------------------------------------------------------------

## Signature : reconnaît une même intention (pile, engagement, frustration).
func signature() -> String:
	var p := "" if pos == Vector3.INF else "%d,%d" % [roundi(pos.x), roundi(pos.z)]
	return "%s|%s|%s|%s|%d" % [type, target_key, verb, p, place_id]


## Description sérialisable (pile d'intentions persistée, reprise après redémarrage).
func describe() -> Dictionary:
	return {"type": type, "label_fr": label_fr, "reason": reason, "target_key": target_key, "verb": verb,
		"concept_id": concept_id, "pos": [pos.x, pos.y, pos.z] if pos != Vector3.INF else [],
		"place_id": place_id, "request": request, "sig": signature()}


func is_running() -> bool:
	return status == RUNNING


func current_step() -> Dictionary:
	return steps[step_i] if step_i < steps.size() else {}


func progress_ratio() -> float:
	return float(step_i) / float(maxi(steps.size(), 1))


# --- Exécution -------------------------------------------------------------------------------------

func update(m, _dt: float) -> int:
	if status != RUNNING:
		return status
	var t: float = m.now()
	if t - t_start > max_duration:
		_leave_step(m)
		return _finish(m, FAILED, "trop long")
	var guard := 0
	while step_i < steps.size() and guard < 8:
		guard += 1
		var st: Dictionary = steps[step_i]
		var r := _STAY
		if not _started:
			if m.is_busy() and str(st["do"]) in ["nav", "act", "jump"]:
				return RUNNING
			_started = true
			_step_t = t
			_waiting = false
			r = _begin(m, st, t)
		else:
			r = _tick(m, st, t)
		if r == _STAY:
			if not _started:
				continue   # étape à (re)commencer tout de suite (nouveau plan, rapprochement)
			return RUNNING
		if r == _FAIL:
			_leave_step(m)
			return _finish(m, FAILED, fail_reason)
		step_i += 1
		_started = false
	if step_i >= steps.size():
		return _finish(m, DONE, "")
	return RUNNING


func abort(m, why := "interrompu") -> void:
	if status != RUNNING:
		return
	_leave_step(m)
	_finish(m, ABORTED, why)


func _finish(m, st: int, why: String) -> int:
	status = st
	fail_reason = why
	t_end = m.now()
	return st


## Quitte proprement l'étape en cours (arrêt du trajet, se relever, se réveiller).
func _leave_step(m) -> void:
	if not _started or step_i >= steps.size():
		return
	var st: Dictionary = steps[step_i]
	match str(st["do"]):
		"nav":
			if _waiting:
				_waiting = false
				m.creature.stop()
		"rest":
			m.creature.stand_up()
		"sleep":
			m.end_sleep()


func _begin(m, st: Dictionary, t: float) -> int:
	match str(st["do"]):
		"nav":
			var goal := _goal(m, st)
			if goal == Vector3.INF:
				fail_reason = "je ne sais plus où c'est" if not st.get("water", false) else "je ne connais pas d'eau"
				return _FAIL
			st["_goal"] = goal
			# S'arrêter au bord d'un objet : son rayon est estimé d'après sa taille apparente.
			var stop := float(st.get("stop", 0.5))
			if str(st.get("key", "")) != "":
				stop += float(m.target_radius(str(st["key"])))
			st["_stop"] = stop
			_arrival = {}
			var r: String = m.start_nav(self, goal, stop, str(st.get("pace", "walk")))
			if r == "near":
				return _NEXT
			if r != "":
				fail_reason = r
				return _FAIL
			_waiting = true
			_deadline = t + float(st.get("_eta", 30.0))
			return _STAY
		"act":
			# _waiting d'abord : un geste impossible (« trop loin ») répond sans attendre.
			_act_result = {}
			_waiting = true
			_deadline = t + ACT_TIMEOUT
			var r2: String = m.start_action(self, st)
			if r2 != "":
				_waiting = false
				if r2 == "trop loin" and _approach_again(st):
					return _STAY
				fail_reason = r2
				return _NEXT if st.get("optional", false) else _FAIL
			return _STAY
		"jump":
			_jump_result = {}
			_waiting = true
			_deadline = t + JUMP_TIMEOUT
			var r3: String = m.start_jump(self, str(st.get("key", "")))
			if r3 != "":
				_waiting = false
				fail_reason = r3
				return _FAIL
			return _STAY
		"observe":
			var p := _goal(m, st)
			if p != Vector3.INF:
				m.creature.look_at_point(p + Vector3(0, 0.15, 0), float(st.get("s", 1.0)) + 0.3)
			return _STAY
		"look_around":
			m.creature.play_gesture("look_around")
			_look_t = t
			return _STAY
		"gesture":
			m.creature.play_gesture(str(st.get("name", "stretch")))
			return _STAY
		"face_owner":
			var o: Vector3 = m.owner_point()
			if o != Vector3.INF:
				m.creature.face_toward(o)
				m.creature.look_at_point(o + Vector3(0, 1.0, 0), float(st.get("s", 1.5)) + 0.3)
			return _STAY
		"rest":
			match str(st.get("pose", "sit")):
				"sit":
					m.creature.sit_down()
				"lie":
					m.creature.lie_down()
			return _STAY
		"sleep":
			m.begin_sleep()
			return _STAY
	return _STAY   # "wait"


func _tick(m, st: Dictionary, t: float) -> int:
	var elapsed := t - _step_t
	match str(st["do"]):
		"nav":
			if _waiting:
				if t > _deadline:
					_waiting = false
					m.creature.stop()
					if int(st.get("_tries", 0)) < NAV_RETRIES:
						st["_tries"] = int(st.get("_tries", 0)) + 1
						_started = false
						return _STAY
					fail_reason = "trop long"
					return _FAIL
				# La cible a bougé : on refait le plan (au plus deux fois).
				if str(st.get("key", "")) != "" and t - float(st.get("_chk", 0.0)) > 1.0:
					st["_chk"] = t
					var g := _goal(m, st)
					if g != Vector3.INF and _flat(g, st["_goal"]) > 1.5 and int(st.get("_moves", 0)) < 2:
						st["_moves"] = int(st.get("_moves", 0)) + 1
						_waiting = false
						_started = false
				return _STAY
			if _arrival.is_empty():
				return _STAY
			var here: Vector3 = m.self_pos()
			var goal := _goal(m, st)
			var stop := float(st.get("_stop", st.get("stop", 0.5)))
			if goal != Vector3.INF and _flat(here, goal) <= stop + 0.1:
				return _NEXT
			# Fin du plan (cellule libre la plus proche d'un objet « solide ») : approche directe.
			if goal != Vector3.INF and not st.get("_direct", false) and _flat(here, goal) < 3.5:
				st["_direct"] = true
				_arrival = {}
				_waiting = true
				_deadline = t + 8.0
				m.start_direct(self, goal, stop)
				return _STAY
			if int(st.get("_tries", 0)) < NAV_RETRIES:
				st["_tries"] = int(st.get("_tries", 0)) + 1
				_started = false
				return _STAY
			fail_reason = str(_arrival.get("reason", "")) if str(_arrival.get("reason", "")) != "" else "pas réussi à y arriver"
			return _FAIL
		"act":
			if _waiting:
				if t > _deadline:
					_waiting = false
					fail_reason = "geste bloqué"
					return _FAIL
				return _STAY
			var f := str(_act_result.get("fail", ""))
			if f == "trop loin" and _approach_again(st):
				return _STAY
			# L'expérience elle-même a eu lieu : une réponse du monde (« immobile », « pas comestible »)
			# est un résultat appris, pas un échec ; un sous-but raté (prendre, remplir) arrête la chaîne.
			if f != "" and not st.get("optional", false) and not (st.get("experiment", false) and not f in MOTOR_FAILS):
				fail_reason = f
				return _FAIL
			return _NEXT
		"jump":
			if _waiting:
				if t > _deadline:
					_waiting = false
					fail_reason = "saut perdu"
					return _FAIL
				return _STAY
			if str(_jump_result.get("landed_on", "")) == str(st.get("key", "?")):
				return _NEXT
			fail_reason = "saut raté"
			return _FAIL
		"look_around":
			if t - _look_t > 1.1:
				_look_t = t
				var a: float = m.rng.randf_range(-PI, PI)
				var here2: Vector3 = m.self_pos()
				m.creature.look_at_point(here2 + Vector3(cos(a) * 4.0, 0.4, sin(a) * 4.0), 1.0)
			return _NEXT if elapsed >= float(st.get("s", 3.0)) else _STAY
		"rest":
			var until := float(st.get("until", 2.0))
			if elapsed >= float(st.get("s", 20.0)) or m.needs.energy >= until:
				m.creature.stand_up()
				return _NEXT
			return _STAY
		"sleep":
			if m.needs.energy >= float(st.get("until", 0.97)) or elapsed >= float(st.get("max_s", 7200.0)) or m.wake_requested():
				m.end_sleep()
				return _NEXT
			return _STAY
	return _NEXT if elapsed >= float(st.get("s", 1.0)) else _STAY


## Moyens-fins : se rapprocher (rayon de l'objet revu par l'esprit) puis réessayer le geste.
func _approach_again(st: Dictionary) -> bool:
	if int(st.get("_tries", 0)) >= 2 or str(st.get("key", "")) == "":
		return false
	st["_tries"] = int(st.get("_tries", 0)) + 1
	steps.insert(step_i, {"do": "nav", "key": st["key"], "stop": 0.1, "pace": "walk"})
	_started = false
	return true


func _goal(m, st: Dictionary) -> Vector3:
	if str(st.get("key", "")) != "":
		var inst: Dictionary = m.beliefs.instance(str(st["key"]))
		if inst.is_empty() or bool(inst.get("gone", false)):
			return Vector3.INF
		return inst["pos"]
	if st.get("water", false):
		return m.nearest_water(m.self_pos())
	if st.get("owner", false):
		return m.owner_point()
	var p: Variant = st.get("pos", Vector3.INF)
	return p if p is Vector3 else Vector3.INF


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- Rappels du corps (via Mind) -------------------------------------------------------------------

func on_arrived(ok: bool, why: String) -> void:
	if status != RUNNING or not _waiting or step_i >= steps.size() or str(steps[step_i]["do"]) != "nav":
		return
	_waiting = false
	_arrival = {"ok": ok, "reason": why}


func on_action_done(res: Dictionary) -> void:
	results.append(res)
	if status != RUNNING or step_i >= steps.size() or str(steps[step_i]["do"]) != "act":
		return
	_waiting = false
	_act_result = res


func on_jump_finished(res: Dictionary) -> void:
	jumps.append(res)
	if status != RUNNING or step_i >= steps.size() or str(steps[step_i]["do"]) != "jump":
		return
	_waiting = false
	_jump_result = res
