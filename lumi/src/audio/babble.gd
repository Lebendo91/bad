class_name Babble
extends Node
## Babillage de Lumi : une petite note voyelle (Synth.blip) par syllabe du texte, pas de
## synthèse vocale. Intonation : question montante, exclamation bondissante, valence
## émotionnelle (plus aigu et plus vif quand Lumi est content). L'enveloppe `mouth_level`
## (0..1, mise à jour à chaque image) anime la bouche du personnage.
##
## Les sons sont générés une fois, dans un fil de travail, au démarrage. Si `listen_events`
## est vrai, le babillage suit Events.speech_started(text, duration).

signal finished()

const BASE_PITCH := 470.0
const SHORT_DUR := 0.085
const LONG_DUR := 0.13
const PERIOD := 0.125          ## durée moyenne d'une syllabe
const COMMA_PAUSE := 0.14
const SENTENCE_PAUSE := 0.26
const MAX_DURATION := 7.0
const MAX_SYLLABLES := 60
## Voyelles : 0 a, 1 e, 2 i, 3 o, 4 u/ou. Ouverture de bouche et arrondi par voyelle.
const OPEN := [1.0, 0.72, 0.55, 0.85, 0.6]
const ROUND := [0.1, 0.15, 0.0, 0.8, 1.0]

var mouth_level := 0.0         ## ouverture de la bouche (0..1)
var mouth_round := 0.0         ## arrondi (0 étiré .. 1 « o »)
var mouth_target: Object = null    ## corps de Lumi : set_mouth_level(level), speak(d), mood
var listen_events := true
var volume_db := -13.0
var valence := 0.0             ## utilisé si mouth_target n'a pas de « mood »
var enabled := true            ## false : bouche animée sans son

var _blips: Array = []         ## [voyelle][0 court | 1 long] -> AudioStreamWAV
var _task := -1
var _ready_sounds := false
var _players: Array[AudioStreamPlayer] = []
var _next_player := 0
var _plan: Array = []
var _t := 0.0
var _dur := 0.0
var _next_event := 0
var _speaking := false


func _ready() -> void:
	var bus := "Voice" if AudioServer.get_bus_index("Voice") >= 0 else "Master"
	for i in 3:
		var p := AudioStreamPlayer.new()
		p.bus = bus
		add_child(p)
		_players.append(p)
	_task = WorkerThreadPool.add_task(_generate, false, "Babillage de Lumi")
	if listen_events:
		DialogueUtil.connect_event("speech_started", _on_speech_started)


func _exit_tree() -> void:
	DialogueUtil.disconnect_event("speech_started", _on_speech_started)
	for p in _players:
		p.stop()
		p.stream = null
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _generate() -> void:
	var out: Array = []
	for v in 5:
		out.append([
			Synth.to_wav(Synth.blip(BASE_PITCH, SHORT_DUR, v, 29 + v)),
			Synth.to_wav(Synth.blip(BASE_PITCH * 0.97, LONG_DUR, v, 41 + v)),
		])
	_blips = out


func is_ready() -> bool:
	return _ready_sounds


func is_speaking() -> bool:
	return _speaking


func speak(text: String, duration := -1.0) -> void:
	var d := duration if duration > 0.0 else estimate_duration(text)
	_plan = plan(text, d, _current_valence())
	_t = 0.0
	_next_event = 0
	_dur = d
	_speaking = not _plan.is_empty()
	if _speaking and mouth_target != null and is_instance_valid(mouth_target) and mouth_target.has_method("speak"):
		mouth_target.call("speak", d)


func stop() -> void:
	_speaking = false
	_plan = []


func _on_speech_started(text: String, duration: float) -> void:
	speak(text, duration)


func _current_valence() -> float:
	if mouth_target != null and is_instance_valid(mouth_target) and "mood" in mouth_target:
		var m: Variant = mouth_target.get("mood")
		if m is Dictionary and (m.get("valence") is float or m.get("valence") is int):
			return clampf(float(m["valence"]), -1.0, 1.0)
	return clampf(valence, -1.0, 1.0)


func _process(delta: float) -> void:
	if not _ready_sounds and _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_ready_sounds = _blips.size() == 5
	var target := 0.0
	var round_target := mouth_round
	if _speaking:
		_t += delta
		while _next_event < _plan.size() and float(_plan[_next_event]["t"]) <= _t:
			_play(_plan[_next_event])
			_next_event += 1
		for k in range(maxi(0, _next_event - 2), _next_event):
			var ev: Dictionary = _plan[k]
			var ph := (_t - float(ev["t"])) / float(ev["d"])
			if ph >= 0.0 and ph <= 1.0:
				target = maxf(target, float(ev["amp"]) * pow(sin(PI * ph), 0.7))
				round_target = float(ev["round"])
		if _t > _dur + 0.12:
			_speaking = false
			finished.emit()
	# Ouverture rapide, fermeture un peu plus douce.
	var k_rate := 38.0 if target > mouth_level else 22.0
	mouth_level = lerpf(mouth_level, target, 1.0 - exp(-k_rate * delta))
	if mouth_level < 0.002:
		mouth_level = 0.0
	mouth_round = lerpf(mouth_round, round_target, 1.0 - exp(-12.0 * delta))
	if mouth_target != null and is_instance_valid(mouth_target) and mouth_target.has_method("set_mouth_level"):
		mouth_target.call("set_mouth_level", mouth_level)


func _play(ev: Dictionary) -> void:
	if not enabled or not _ready_sounds:
		return
	var p := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = _blips[int(ev["vowel"])][1 if ev["long"] else 0]
	p.pitch_scale = float(ev["pitch"])
	p.volume_db = volume_db + float(ev["gain_db"])
	p.play()


# --- Analyse du texte (fonctions pures, testables) ------------------------------------------------

## Syllabes : [{vowel, word_end, pause}] où pause ∈ {"", ",", "."} suit la syllabe.
static func syllabify(text: String) -> Array:
	var out: Array = []
	var word := ""
	var folded := DialogueUtil.fold(text)
	for i in folded.length() + 1:
		var ch := folded[i] if i < folded.length() else " "
		var c := ch.unicode_at(0)
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57):
			word += ch
			continue
		if word != "":
			for v in _word_vowels(word):
				out.append({"vowel": v, "word_end": false, "pause": ""})
			if out.size() > 0:
				out[-1]["word_end"] = true
			word = ""
		if out.size() > 0:
			if ch in ",;:—–":
				out[-1]["pause"] = ","
			elif ch in ".!?…":
				out[-1]["pause"] = "."
		if out.size() >= MAX_SYLLABLES:
			break
	return out


## Groupes vocaliques d'un mot français (heuristique : « e » final muet retiré).
static func _word_vowels(word: String) -> Array:
	var groups: Array[String] = []
	var g := ""
	for ch in word:
		if ch in "aeiouy":
			g += ch
		else:
			if g != "":
				groups.append(g)
			g = ""
	if g != "":
		groups.append(g)
	if groups.size() > 1:
		var last := groups[-1]
		if last == "e" and (word.ends_with("e") or word.ends_with("es") or word.ends_with("ent")):
			groups.pop_back()
	var out: Array = []
	if groups.is_empty():
		var n := mini(word.length(), 3) if word.is_valid_int() else 1
		for i in n:
			out.append(4)
		return out
	for gr in groups:
		if gr.contains("ou") or gr == "u":
			out.append(4)
		elif gr.contains("o") or gr.contains("au"):
			out.append(3)
		elif gr.contains("oi") or (gr.contains("a") and not gr.contains("ai")):
			out.append(0)
		elif (gr.contains("i") and not gr.contains("ai") and not gr.contains("ei")) or gr.contains("y"):
			out.append(2)
		else:
			out.append(1)
	return out


## Durée naturelle de la parole pour ce texte (secondes).
static func estimate_duration(text: String) -> float:
	var syl := syllabify(text)
	if syl.is_empty():
		return 0.6
	var period := lerpf(PERIOD, 0.09, clampf((syl.size() - 30) / 30.0, 0.0, 1.0))
	var total := 0.1
	for s in syl:
		total += period
		if s["pause"] == ",":
			total += COMMA_PAUSE
		elif s["pause"] == ".":
			total += SENTENCE_PAUSE
	return clampf(total, 0.5, MAX_DURATION)


## Partition du babillage : [{t, d, vowel, long, pitch, gain_db, amp, round}], ajustée à `duration`.
static func plan(text: String, duration: float, val := 0.0) -> Array:
	var syl := syllabify(text)
	if syl.is_empty():
		return []
	var natural := estimate_duration(text)
	var k := clampf(duration / maxf(natural, 0.01), 0.5, 2.0)
	var period := lerpf(PERIOD, 0.09, clampf((syl.size() - 30) / 30.0, 0.0, 1.0)) * k
	var trimmed := text.strip_edges()
	var question := trimmed.ends_with("?")
	var exclaim := trimmed.contains("!")
	var events: Array = []
	var t := 0.08 * k
	var n := syl.size()
	# Début de la phrase courante (pour l'intonation de chaque phrase).
	var sentence_start := 0
	for i in n:
		var s: Dictionary = syl[i]
		var sentence_end := i
		while sentence_end < n - 1 and syl[sentence_end]["pause"] != ".":
			sentence_end += 1
		var pos := float(i - sentence_start) / maxf(1.0, float(sentence_end - sentence_start))
		var pitch := 1.0 + 0.1 * val - 0.08 * pos
		var to_end := sentence_end - i
		if question and sentence_end == n - 1 and to_end < 3:
			pitch += [0.28, 0.18, 0.1][to_end]
		if exclaim:
			pitch += 0.07 + (0.07 if i % 2 == 0 else -0.05)
		pitch += (MathX.hash01(i * 31 + int(s["vowel"]) * 7 + text.length()) - 0.5) * 0.08
		var is_long: bool = s["pause"] != "" or i == n - 1
		var d: float = (LONG_DUR if is_long else SHORT_DUR) * clampf(k, 0.8, 1.3)
		var v := int(s["vowel"])
		events.append({"t": t, "d": d, "vowel": v, "long": is_long,
			"pitch": clampf(pitch, 0.75, 1.45), "gain_db": (1.5 if is_long else 0.0) - 2.0 * pos,
			"amp": float(OPEN[v]) * (0.85 + 0.15 * float(is_long)), "round": float(ROUND[v])})
		t += period
		if s["pause"] == ",":
			t += COMMA_PAUSE * k
		elif s["pause"] == ".":
			t += SENTENCE_PAUSE * k
			sentence_start = i + 1
	return events
