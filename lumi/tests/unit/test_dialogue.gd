extends LumiTest
## Dialogue sans modèle : prompt (contenu et budget), repli varié et honnête, nettoyage des
## réponses, flux complet (événements, esprit, mémoire) non bloquant.

const SNAP := {
	"emotions": {"curiosity": 0.85, "joy": 0.55, "sadness": 0.05, "attachment": 0.7},
	"needs": {"energy": 0.8, "satiety": 0.2, "comfort": 0.9},
	"intention": {"type": "observe", "target": "la grenouille"},
	"place": "pond",
	"personality": {"curiosity": 0.9, "boldness": 0.3, "playfulness": 0.65},
	"known_names": ["pomme", "marguerite"],
	"recent_events": ["tu as découvert une grenouille"],
	"recent_discoveries": ["une grenouille"],
	"hour": 15.5,
}


class FakeMind extends RefCounted:
	var calls: Array = []
	var snap := {}

	func get_snapshot() -> Dictionary:
		return snap

	func on_owner_message(text: String, intent: Dictionary) -> void:
		calls.append([text, intent])


class FakeStore extends RefCounted:
	var added: Array = []

	func add_message(role: String, text: String, intent: Dictionary = {}) -> int:
		added.append([role, text, intent])
		return added.size()

	func recent_messages(_n: int = 20) -> Array[Dictionary]:
		return [{"id": 1, "t": 0.0, "role": "owner", "text": "Coucou d'hier", "intent": {}},
			{"id": 2, "t": 1.0, "role": "lumi", "text": "Bonjour !", "intent": {}}]


var events: Array = []


func run() -> void:
	_test_prompt()
	_test_budget()
	_test_fallback()
	_test_clean()
	await _test_flow()


func _test_prompt() -> void:
	var b := PromptBuilder.new()
	var hist := [{"role": "owner", "text": "Bonjour Lumi"}, {"role": "lumi", "text": "Coucou !"},
		{"role": "owner", "text": "Tu vas bien ?"}, {"role": "lumi", "text": "Oui, merci."}]
	var msgs := b.build("Tu te souviens de la pomme ?", SNAP, ["Lumi a goûté une pomme : sucrée."], hist, "Paul")
	var sys: String = msgs[0]["content"]
	check(msgs[0]["role"] == "system", "message système en tête")
	for needle in ["Lumi", "une ou deux phrases", "emoji", "astérisques", "humain", "n'invente rien",
			"très curieux", "Paul", "pomme, marguerite", "près de l'étang", "observer la grenouille",
			"curiosité", "faim", "goûté une pomme", "grenouille", "15 h 30"]:
		check(sys.contains(needle), "le prompt contient « %s »" % needle)
	check(msgs[-1]["role"] == "user" and msgs[-1]["content"] == "Tu te souviens de la pomme ?", "message du propriétaire en dernier")
	var alternate := true
	for i in range(2, msgs.size()):
		if msgs[i]["role"] == msgs[i - 1]["role"]:
			alternate = false
	check(alternate and msgs[1]["role"] == "user", "rôles alternés, en commençant par user")
	check(msgs.size() == 6, "4 échanges récents + système + message (%d)" % msgs.size())
	var none := b.build("Bonjour", {}, [], [], "")
	check(none[0]["content"].contains("aucun souvenir précis") and none[0]["content"].contains("ne connais pas encore le prénom"), "sans état : honnête sur ce qui manque")


func _test_budget() -> void:
	var b := PromptBuilder.new()
	b.context_tokens = 700
	b.max_tokens = 90
	var mems: Array = []
	for i in 10:
		mems.append("Souvenir numéro %d : une longue histoire de pommes, de grenouilles et de cailloux près de l'eau, racontée avec beaucoup de détails inutiles." % i)
	var hist: Array = []
	for i in 12:
		hist.append({"role": "owner" if i % 2 == 0 else "lumi", "text": "Message %d avec un peu de texte pour remplir le contexte de la conversation." % i})
	var msgs := b.build("Que fais-tu ?", SNAP, mems, hist, "Paul")
	var total := 0
	for m in msgs:
		total += PromptBuilder.estimate_tokens(m["content"]) + PromptBuilder.MESSAGE_OVERHEAD
	var budget := 700 - 90 - PromptBuilder.SAFETY_MARGIN
	check(total <= budget, "prompt dans le budget (%d ≤ %d jetons)" % [total, budget])
	check(b.last_report["dropped"].size() > 0, "des sections ont été écartées (%s)" % [b.last_report["dropped"]])
	check(msgs[0]["content"].begins_with(PromptBuilder.RULES), "règles toujours présentes")
	check(msgs[-1]["content"] == "Que fais-tu ?", "message courant toujours présent")
	if msgs.size() > 2:
		check(msgs[-2]["content"].contains("Message 11"), "les échanges les plus récents sont gardés")
	var big := PromptBuilder.new()
	var all := big.build("Que fais-tu ?", SNAP, mems.slice(0, 4), hist, "Paul")
	check(big.last_report["dropped"].is_empty() and big.last_report["tokens"] <= 3072 - 90, "contexte 3072 : tout tient (%d jetons)" % big.last_report["tokens"])
	check(all.size() == 8, "6 derniers messages gardés (%d messages)" % all.size())


func _test_fallback() -> void:
	var f := FallbackTalk.new(1234)
	var intents := ["greeting", "farewell", "how_are_you", "whats_up", "come_here", "look", "praise",
		"scold", "memory_question", "sleep", "play", "affection", "question", "unknown"]
	for it in intents:
		var r := f.reply({"intent": it, "slots": {}, "sentiment": 0.0, "normalized": ""}, SNAP, {"owner_name": "Paul"})
		check(r.length() > 1 and r.length() <= 160 and not r.contains("{") and not r.contains("*"), "repli « %s » : %s" % [it, r])
	var seen := {}
	var prev := ""
	var repeat := false
	for i in 8:
		var r := f.reply({"intent": "greeting", "slots": {}}, SNAP, {"owner_name": "Paul"})
		seen[r] = true
		repeat = repeat or r == prev
		prev = r
	check(seen.size() >= 4 and not repeat, "salutations variées, sans répétition immédiate (%d)" % seen.size())
	var how := f.reply(Nlu.parse("Comment ça va ?"), SNAP, {})
	check(how.contains("curieux") or how.contains("faim") or how.contains("joyeux"), "« ça va ? » répond depuis l'état : %s" % how)
	var what := FallbackTalk.new(7).reply(Nlu.parse("Tu fais quoi ?"), SNAP, {})
	check(what.contains("grenouille") or what.contains("étang"), "« tu fais quoi ? » depuis l'activité : %s" % what)
	var teach := f.reply(Nlu.parse("C'est une marguerite"), SNAP, {})
	check(teach.to_lower().contains("marguerite"), "nom appris répété : %s" % teach)
	var owner := f.reply(Nlu.parse("Je m'appelle Éloïse"), {}, {})
	check(owner.contains("Éloïse"), "prénom repris : %s" % owner)
	var mem := f.reply(Nlu.parse("Tu te souviens ?"), SNAP, {"memories": ["J'ai goûté une baie bleue"]})
	check(mem.contains("baie bleue"), "souvenir réel cité : %s" % mem)
	var nomem := f.reply(Nlu.parse("Tu te souviens ?"), SNAP, {"memories": []})
	check(nomem.contains("souviens pas") or nomem.contains("sais plus"), "pas de souvenir inventé : %s" % nomem)
	var hungry := f.reply(Nlu.parse("Tu as faim ?"), SNAP, {})
	check(hungry.contains("faim") and hungry.begins_with("Oui"), "faim tirée des besoins : %s" % hungry)
	var g := FallbackTalk.new(3)
	var first := g.reply(Nlu.parse("Salut"), {}, {"llm_status": "missing"})
	var second := g.reply(Nlu.parse("Salut"), {}, {"llm_status": "missing"})
	check(first.contains("modèle de langage") and not second.contains("modèle de langage"), "absence de modèle signalée une seule fois")
	check(not FallbackTalk.new(3).reply(Nlu.parse("Salut"), {}, {"llm_status": "disabled"}).contains("modèle"), "pas de rappel si désactivé volontairement")


func _test_clean() -> void:
	check(Dialogue.clean_reply("Lumi : Bonjour ! 😊 Je suis content. Et toi ? Encore une phrase.") == "Bonjour ! Je suis content.", "préfixe, emoji, 2 phrases max")
	check(Dialogue.clean_reply("<think>je réfléchis</think>*sourit* Coucou !") == "Coucou !", "réflexion et didascalie retirées")
	check(Dialogue.clean_reply("« Oui,\n\nj'aime les pommes. »") == "Oui, j'aime les pommes.", "guillemets et retours à la ligne")
	check(Dialogue.clean_reply("J'ai vu une grenouille. Elle sautait dans", true) == "J'ai vu une grenouille.", "phrase coupée retirée")
	check(Dialogue.clean_reply("<|im_end|>") == "", "jetons spéciaux seuls : vide")
	check(Dialogue.clean_reply("a ".repeat(200)).length() <= 241, "longueur bornée")


func _test_flow() -> void:
	var ev: Node = root.get_node("Events")
	ev.connect("owner_message", func(t: String) -> void: events.append(["owner_message", [t]]))
	ev.connect("lumi_said", func(t: String) -> void: events.append(["lumi_said", [t]]))
	ev.connect("speech_started", func(t: String, d: float) -> void: events.append(["speech_started", [t, d]]))
	ev.connect("speech_finished", func() -> void: events.append(["speech_finished", []]))
	ev.connect("thinking_changed", func(on: bool) -> void: events.append(["thinking_changed", [on]]))
	var mind := FakeMind.new()
	mind.snap = SNAP
	var store := FakeStore.new()
	var d := Dialogue.new()
	d.auto_start = false
	root.add_child(d)
	d.start_llm({"backend": "none"})
	d.setup(mind, store, func(q: String, n: int) -> Array[String]: return ["souvenir de " + q.left(10)])
	check(d.llm_status()["state"] == "disabled", "backend none -> désactivé")
	check(d.get_history().size() == 2, "historique repris de la mémoire")
	d.send("Bonjour, je m'appelle Paul !")
	check(not events.any(func(e: Array) -> bool: return e[0] == "lumi_said"), "send() ne bloque pas (pas de réponse immédiate)")
	check(d.is_thinking(), "réflexion en cours")
	var t0 := Time.get_ticks_msec()
	while not events.any(func(e: Array) -> bool: return e[0] == "speech_finished") and Time.get_ticks_msec() - t0 < 15000:
		await process_frame
	var names: Array = events.map(func(e: Array) -> String: return e[0])
	check(names == ["owner_message", "thinking_changed", "thinking_changed", "lumi_said", "speech_started", "speech_finished"], "ordre des événements : %s" % [names])
	var said: String = events.filter(func(e: Array) -> bool: return e[0] == "lumi_said")[0][1][0]
	check(said.length() > 0, "Lumi a répondu : %s" % said)
	check(mind.calls.size() == 1 and mind.calls[0][1]["intent"] == "owner_name" and mind.calls[0][1]["slots"]["name"] == "Paul", "esprit informé (owner_name, Paul)")
	check(store.added.size() == 2 and store.added[0][0] == "owner" and store.added[1][0] == "lumi", "messages enregistrés (owner puis lumi)")
	var started: Array = events.filter(func(e: Array) -> bool: return e[0] == "speech_started")[0][1]
	check(started[1] > 0.3, "durée de parole positive (%.2f s)" % started[1])
	check(d.owner_name == "Paul", "prénom retenu pour la session")
	d.queue_free()

