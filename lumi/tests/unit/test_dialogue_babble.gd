extends LumiTest
## Babillage : syllabes, durée, intonation, génération en fil de travail, enveloppe de bouche.


class FakeBody extends RefCounted:
	var levels: Array[float] = []
	var spoke := 0.0
	var mood := {"valence": 0.6}

	func set_mouth_level(level: float) -> void:
		levels.append(level)

	func speak(duration: float) -> void:
		spoke = duration


func run() -> void:
	var syl := Babble.syllabify("Bonjour Paul, je suis Lumi !")
	check(syl.size() >= 6 and syl.size() <= 9, "syllabes comptées (%d)" % syl.size())
	check(syl[2]["pause"] == "," and syl[-1]["pause"] == ".", "pauses de ponctuation")
	var short := Babble.estimate_duration("Oui !")
	var long := Babble.estimate_duration("Je me souviens de la grenouille qui sautait près de l'étang, c'était drôle.")
	check(short > 0.3 and long > short and long <= Babble.MAX_DURATION, "durée croissante et bornée (%.2f s, %.2f s)" % [short, long])
	check(Babble.estimate_duration("a ".repeat(300)) <= Babble.MAX_DURATION, "texte très long : durée bornée")

	var q := Babble.plan("Tu viens avec moi ?", 1.5, 0.0)
	var s := Babble.plan("Tu viens avec moi.", 1.5, 0.0)
	check(q[-1]["pitch"] > s[-1]["pitch"] + 0.15, "question : fin montante (%.2f > %.2f)" % [q[-1]["pitch"], s[-1]["pitch"]])
	var happy := Babble.plan("Bonjour mon ami", 1.2, 1.0)
	var sad := Babble.plan("Bonjour mon ami", 1.2, -1.0)
	check(_mean(happy) > _mean(sad) + 0.1, "valence : plus aigu quand content")
	var ex := Babble.plan("Oh oui, super, bravo !", 1.5, 0.0)
	check(_spread(ex) > _spread(Babble.plan("Oh oui, super, bravo.", 1.5, 0.0)), "exclamation : intonation bondissante")
	check(q[-1]["t"] < 1.5 and q[0]["t"] >= 0.0, "partition contenue dans la durée")

	var b := Babble.new()
	var body := FakeBody.new()
	b.mouth_target = body
	root.add_child(b)
	var t0 := Time.get_ticks_msec()
	while not b.is_ready() and Time.get_ticks_msec() - t0 < 10000:
		await process_frame
	check(b.is_ready(), "sons générés dans un fil de travail (%d ms)" % (Time.get_ticks_msec() - t0))

	# Parole déclenchée par le bus d'événements.
	var dur := Babble.estimate_duration("Bonjour Paul ! Je suis content.")
	root.get_node("Events").emit_signal("speech_started", "Bonjour Paul ! Je suis content.", dur)
	check(b.is_speaking() and is_equal_approx(body.spoke, dur), "Events.speech_started -> babillage")
	var peak := 0.0
	var open_frames := 0
	var frames_n := int((dur + 0.3) * 60.0)
	for i in frames_n:
		await process_frame
		peak = maxf(peak, b.mouth_level)
		if b.mouth_level > 0.1:
			open_frames += 1
	check(peak > 0.4, "bouche ouverte pendant la parole (pic %.2f)" % peak)
	check(open_frames > frames_n / 5, "enveloppe active une bonne partie du temps (%d/%d images)" % [open_frames, frames_n])
	for i in 20:
		await process_frame
	check(not b.is_speaking() and b.mouth_level < 0.02, "bouche refermée après la parole")
	check(body.levels.size() > frames_n and body.levels.max() > 0.4, "niveau transmis au corps (set_mouth_level)")
	b.queue_free()
	for i in 5:
		await frames(1)
		OS.delay_msec(30)   # laisse le serveur audio libérer les lectures terminées


func _mean(plan: Array) -> float:
	var s := 0.0
	for e in plan:
		s += float(e["pitch"])
	return s / plan.size()


func _spread(plan: Array) -> float:
	var m := _mean(plan)
	var s := 0.0
	for e in plan:
		s += absf(float(e["pitch"]) - m)
	return s / plan.size()
