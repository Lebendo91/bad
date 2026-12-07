extends LumiTest
## Compréhension en deux étages (règles, puis modèle contre un FAUX serveur OpenAI local) et
## langage qui grandit (lexique, niveaux, contrôle des réponses, simplification, persistance).

const LlmTest := preload("res://tests/unit/test_dialogue_llm.gd")
const BAVARDAGE := '{"categorie":"bavardage","detail":"","extrait":"","sentiment":0,"taux_certitude":0.8}'


class FakeMind extends Node:
	var calls: Array = []
	var moments: Array = []
	var answer := {}
	var snap := {}

	func get_snapshot() -> Dictionary:
		return snap

	func on_owner_message(text: String, intent: Dictionary) -> Dictionary:
		calls.append([text, intent])
		return answer

	func note_moment(kind: String, text: String, _importance := 0.5) -> void:
		moments.append([kind, text])


func run() -> void:
	_test_rules_first()
	_test_interpret()
	_test_lexicon()
	_test_levels_and_lengths()
	_test_unknown_filter()
	_test_simplify()
	_test_persistence()
	await _test_dialogue()
	await _test_mind_wiring()


func _test_rules_first() -> void:
	check(LlmNlu.rules_suffice(Nlu.parse("je m'appelle Camille")), "règles d'abord : prénom")
	check(LlmNlu.rules_suffice(Nlu.parse("Coucou Lumi !")), "règles d'abord : salutation courte")
	check(LlmNlu.rules_suffice(Nlu.parse("viens ici !")), "règles d'abord : demande simple")
	check(not LlmNlu.rules_suffice(Nlu.parse("tu veux bien venir pres de moi stp ?")), "phrase non reconnue -> modèle")
	check(LlmNlu.rules_suffice(Nlu.parse("approche toi de l'arbre")), "demande avec une cible : les règles l'extraient")
	check(not LlmNlu.rules_suffice(Nlu.parse("tu pourrais aller ailleurs ?")), "cible floue -> modèle")
	check(not LlmNlu.rules_suffice(Nlu.parse("bravo mon grand, t'as réussi à sauter sur la pierre !")), "compliment long -> modèle")
	var rf: Dictionary = LlmNlu.response_format()
	check(rf["type"] == "json_schema" and rf["json_schema"]["schema"]["required"].size() == 5, "sortie JSON imposée (schéma)")


func _test_interpret() -> void:
	var t := "tu pourrais aller jusqu'au nid ?"
	var r := LlmNlu.interpret('{"categorie":"demande_action","detail":"va","extrait":"nid","sentiment":0.1,"taux_certitude":0.9}', t)
	var n: Dictionary = r["nlu"]
	check(r["ok"] and n["intent"] == "go_place" and n["slots"]["target"] == "nid" and n["source"] == "llm", "JSON valide -> go_place, cible « nid » (%s)" % [n])
	for k in ["intent", "intents", "slots", "name", "sentiment", "is_question", "confidence", "normalized", "keywords"]:
		check(n.has(k), "même format que Nlu : %s" % k)
	var fenced := LlmNlu.interpret("Voici :\n```json\n{\"categorie\":\"compliment\",\"detail\":\"\",\"extrait\":\"\",\"sentiment\":0.8,\"taux_certitude\":0.9}\n```", "t'es trop fort")
	check(fenced["ok"] and fenced["nlu"]["intent"] == "praise", "analyseur tolérant (bloc ```json)")
	var bad := LlmNlu.interpret("je ne sais pas", t)
	check(not bad["ok"] and bad["nlu"]["intent"] == Nlu.parse(t)["intent"], "JSON invalide -> résultat des règles")
	var inv := LlmNlu.interpret('{"categorie":"demande_action","detail":"va","extrait":"château","sentiment":0,"taux_certitude":0.9}', "va là-bas")
	check(inv["nlu"]["intent"] == "go_place" and not inv["nlu"]["slots"].has("target") and "extrait" in inv["dropped"], "champ inventé (château) retiré")
	var name := LlmNlu.interpret('{"categorie":"prenom_proprietaire","detail":"","extrait":"Bob","sentiment":0,"taux_certitude":0.9}', "moi c'est la patronne")
	check(name["nlu"]["intent"] == "chitchat" and name["nlu"]["name"] == "", "prénom absent du texte -> bavardage")
	var low := LlmNlu.interpret('{"categorie":"reproche","detail":"","extrait":"","sentiment":-0.5,"taux_certitude":0.2}', "hmm")
	check(low["nlu"]["intent"] == "chitchat", "confiance basse -> bavardage")
	var unk := LlmNlu.interpret('{"categorie":"lancer_fusee","sentiment":0,"taux_certitude":0.9}', "boum")
	check(unk["nlu"]["intent"] == "chitchat", "intention inconnue -> bavardage")
	var pref := LlmNlu.interpret('{"categorie":"preference","detail":"aime_pas","extrait":"araignées","sentiment":-0.5,"taux_certitude":0.9}', "j'aime pas les Araignées")
	check(pref["nlu"]["intent"] == "preference" and pref["nlu"]["slots"]["target"] == "Araignées" and pref["nlu"]["slots"]["liked"] == "non", "préférence : forme écrite par le propriétaire")
	var word := LlmNlu.interpret('{"categorie":"enseigner","detail":"mot","extrait":"flaque","sentiment":0,"taux_certitude":0.9}', "une flaque c'est un peu d'eau")
	check(word["nlu"]["intent"] == "teach_word" and word["nlu"]["slots"]["word"] == "flaque", "enseigner un mot")
	var mood := LlmNlu.interpret(BAVARDAGE, "je suis super content ce soir")
	check(mood["nlu"]["intent"] == "owner_mood" and mood["nlu"]["slots"].get("word", "") == "content", "cohérence : « je suis + humeur »")
	check(LlmNlu.find_span("les Fraises", "moi j'adore les fraises !") == "fraises", "extrait comparé sans article, sans casse")


func _test_lexicon() -> void:
	check(Language.stem("mangeons") == Language.stem("manger") and Language.stem("mangé") == Language.stem("mange"), "racines : manger / mangeons / mangé")
	check(Language.stem("contente") == Language.stem("contents") and Language.stem("jolies") == Language.stem("joli"), "racines : accords")
	var L := _slow_language()
	check(L.knows("Mangé") and L.knows("je") and L.knows("fleurs") and not L.knows("libellule"), "mots de base connus, autres inconnus")
	var r1 := L.hear("Regarde la libellule bleue")
	check(not L.knows("libellule") and r1["new_words"].is_empty(), "entendu 1 fois : pas encore connu")
	L.hear("ronce ronce ronce")
	check(not L.knows("ronce"), "une occurrence par message seulement")
	var r2 := L.hear("Encore une libellule !")
	check(L.knows("libellules") and "libellule" in r2["new_words"], "entendu 2 fois : connu (%s)" % [r2["new_words"]])
	L.hear("c'est une marguerite", Nlu.parse("c'est une marguerite"))
	check(L.knows("marguerite"), "nom enseigné : connu tout de suite")
	L.hear("je m'appelle Camille", Nlu.parse("je m'appelle Camille"))
	check(L.knows("camille") and L.known[Language.stem("camille")]["w"] == "Camille", "prénom : connu tout de suite, forme gardée")
	var rw := L.hear("une flaque c'est un peu d'eau", {"intent": "teach_word", "slots": {"word": "flaque"}})
	check(L.knows("flaque") and "flaque" in rw["new_words"], "mot expliqué : connu tout de suite")
	L.sync_from_snapshot({"known_names": ["pomme de pin"], "owner_name": "Camille"})
	check(L.knows("pomme") and L.knows("pin"), "noms de concepts appris par l'esprit")
	check(L.exchanges == 6 and L.learned_count() == 6, "échanges et mots appris comptés (%d, %d)" % [L.exchanges, L.learned_count()])


func _test_levels_and_lengths() -> void:
	var L := _slow_language()
	check(L.level() == 0, "niveau 0 au départ (babil)")
	for i in int(Language.LEVEL_WORDS[1]):
		L.known["mot%d" % i] = {"w": "mot%d" % i, "src": "heard", "x": 0}
	L.exchanges = int(Language.LEVEL_EXCHANGES[1]) - 1
	check(L.compute_level() == 0, "seuil d'échanges pas atteint : niveau 0")
	var r := L.hear("bonjour")
	check(r["level_up"] == 1 and L.level() == 1, "passage au niveau 1 signalé (%s)" % [r["level_up"]])
	for l in range(2, Language.MAX_LEVEL + 1):
		var M := _slow_language()
		for i in int(Language.LEVEL_WORDS[l]):
			M.known["w%d" % i] = {"w": "w%d" % i, "src": "heard", "x": 0}
		M.exchanges = int(Language.LEVEL_EXCHANGES[l])
		check(M.compute_level() == l, "niveau %d atteint aux seuils (%d mots, %d échanges)" % [l, Language.LEVEL_WORDS[l], Language.LEVEL_EXCHANGES[l]])
	var long_text := "Coucou ! Je suis content de te voir et je veux jouer avec toi dans l'herbe près de l'eau, encore et encore, tout le jour et toute la nuit."
	for l in range(0, Language.MAX_LEVEL + 1):
		var M := _slow_language()
		M.level_override = l
		var c := M.check_reply(long_text)
		var tx := str(c["text"])
		var last := DialogueUtil.fold(tx.rstrip(".!?… ").split(" ", false)[-1])
		check(Language.count_words(tx) <= int(Language.MAX_WORDS[l]) and tx[-1] in ".!?…" and not last in Language.DANGLING,
			"niveau %d : réponse coupée proprement (%s)" % [l, tx])
	check(Language.fit_length("Bonjour Paul ! Je suis content de te voir.", 2) == "Bonjour Paul !", "phrases entières gardées si possible")


func _test_unknown_filter() -> void:
	var L := _slow_language()
	L.level_override = 2
	var c := L.check_reply("Je contemple une cascade.")
	check(not c["ok"] and "contemple" in c["unknown"] and "cascade" in c["unknown"], "mots inconnus détectés (%s)" % [c["unknown"]])
	check(L.check_reply("Je contemple une cascade.", "Tu contemples la cascade ?")["ok"], "mots que le propriétaire vient d'écrire permis")
	check(L.check_reply("Je vois une fleur.")["ok"], "mots connus : réponse acceptée")
	var M := _slow_language()
	M.level_override = 4
	check(M.check_reply("Je vois une cascade.")["ok"] and not L.check_reply("Je vois une cascade.")["ok"], "seuil selon le niveau (1 inconnu sur 4 : niveau 4 oui, niveau 2 non)")


func _test_simplify() -> void:
	var L := _slow_language()
	var src := "Je suis curieux, je regarde une grenouille près de l'eau qui brille."
	for l in range(0, Language.MAX_LEVEL + 1):
		var s := L.simplify(src, l)
		check(s != "" and Language.count_words(s) <= int(Language.MAX_WORDS[l]), "simplify niveau %d : « %s »" % [l, s])
		if l <= 2:
			var all_known := true
			for wd in Language.words_of(s):
				all_known = all_known and L.knows(str(wd["f"]))
			check(all_known, "simplify niveau %d : seulement des mots connus" % l)
		if l == 2:
			check(not (" " + DialogueUtil.fold(s) + " ").contains(" qui "), "niveau 2 : sans subordonnée")
	check(L.simplify("Xylophone quantique !", 0) in Language.BABBLE, "rien de connu : babil")
	check(L.simplify("Oui, j'ai un peu faim.", 1) == "Oui faim.", "mots juxtaposés : %s" % L.simplify("Oui, j'ai un peu faim.", 1))


func _test_persistence() -> void:
	var dir := "user://lumi/test/language_%d" % OS.get_process_id()
	var st := MemoryStore.new()
	check(st.open(dir + "/lumi.db"), "base temporaire ouverte")
	var L := _slow_language()
	L.hear("Regarde la libellule")
	L.hear("Encore la libellule")
	L.hear("je m'appelle Camille", Nlu.parse("je m'appelle Camille"))
	check(L.save_to(st) and not L.dirty, "lexique écrit (instantané « %s »)" % Language.SNAPSHOT_NAME)
	st.close()
	var st2 := MemoryStore.new()
	st2.open(dir + "/lumi.db")
	var L2 := _slow_language()
	check(L2.load_from(st2), "lexique relu après réouverture")
	check(L2.knows("libellule") and L2.knows("Camille") and L2.exchanges == 3 and L2.heard.size() == L.heard.size(), "mots, échanges et mots entendus conservés")
	st2.close()


func _wait(cond: Callable, timeout_s: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > int(timeout_s * 1000.0):
			return false
		await process_frame
		OS.delay_msec(1)
	return true


func _test_dialogue() -> void:
	var fake = LlmTest.FakeLlm.new()
	root.add_child(fake)
	var port := LlmServer.find_free_port(8641, 8690)
	check(port > 0 and fake.start(port), "faux serveur sur 127.0.0.1:%d" % port)
	fake.reply = "Oui !"
	var said: Array = []
	var thinking: Array = []
	var ev: Node = root.get_node("Events")
	var cb_said := func(t: String) -> void: said.append(t)
	var cb_think := func(on: bool) -> void: thinking.append(on)
	ev.connect("lumi_said", cb_said)
	ev.connect("thinking_changed", cb_think)
	var mind := FakeMind.new()
	root.add_child(mind)
	var d := Dialogue.new()
	d.auto_start = false
	root.add_child(d)
	d.start_llm({"backend": "external", "external_url": "http://127.0.0.1:%d/v1" % port, "timeout_s": 3.0})
	d.setup(mind, null)
	check(await _wait(func() -> bool: return d.llm_ready(), 10.0), "dialogue : modèle prêt")
	await _wait(func() -> bool: return fake.chat_requests().size() > 0 and not d.client.is_busy(), 5.0)
	d.language.level_override = 3
	var json_reqs := func() -> Array: return fake.chat_requests().filter(func(r: Dictionary) -> bool: return r["json"] is Dictionary and r["json"].has("response_format"))

	# 1. Règles d'abord : aucun appel de compréhension.
	said.clear()
	d.send("je m'appelle Camille")
	check(await _wait(func() -> bool: return said.size() > 0, 8.0), "réponse au prénom")
	check(json_reqs.call().is_empty(), "« je m'appelle Camille » : aucun appel au modèle pour comprendre")
	check(mind.calls[-1][1]["intent"] == "owner_name" and mind.calls[-1][1]["slots"]["name"] == "Camille", "esprit informé par les règles")

	# 2. JSON valide : demande d'action, Lumi « réfléchit » pendant ce temps.
	fake.json_reply = '{"categorie":"demande_action","detail":"viens","extrait":"","sentiment":0.3,"taux_certitude":0.9}'
	said.clear()
	thinking.clear()
	d.send("tu veux bien venir pres de moi stp ?")
	check(d.is_thinking() and thinking == [true], "Lumi réfléchit pendant la compréhension")
	check(await _wait(func() -> bool: return said.size() > 0, 8.0), "réponse après compréhension par le modèle")
	var jr: Array = json_reqs.call()
	check(jr.size() == 1 and int(jr[0]["json"]["max_tokens"]) == LlmNlu.MAX_TOKENS and float(jr[0]["json"]["temperature"]) == 0.0, "une requête courte de compréhension (JSON imposé)")
	var it: Dictionary = mind.calls[-1][1]
	check(it["intent"] == "come_here" and it["source"] == "llm", "demande comprise et transmise à l'esprit : %s" % it["intent"])
	check(thinking == [true, false], "réflexion terminée à la réponse (%s)" % [thinking])
	var sys: String = fake.chat_requests()[-1]["json"]["messages"][0]["content"]
	check(sys.contains("il te demande de venir près de lui") and sys.contains(Language.STYLE[3]) and sys.contains("Les seuls mots que tu connais"), "prompt de réponse : compréhension, style du niveau, mots permis")

	# 3. JSON invalide -> règles.
	fake.json_reply = "euh je sais pas"
	said.clear()
	d.send("t'as faim ou pas ?")
	check(await _wait(func() -> bool: return said.size() > 0, 8.0), "réponse malgré un JSON invalide")
	check(mind.calls[-1][1]["intent"] == Nlu.parse("t'as faim ou pas ?")["intent"] and not mind.calls[-1][1].has("source"), "JSON invalide -> résultat des règles")

	# 4. Champ inventé retiré ; l'esprit ne peut pas : la réponse le dit honnêtement.
	fake.json_reply = '{"categorie":"demande_action","detail":"va","extrait":"château","sentiment":0,"taux_certitude":0.9}'
	mind.answer = {"request": "go_place", "request_ok": false, "request_why": "tu ne connais pas cet endroit"}
	said.clear()
	d.send("tu pourrais aller ailleurs ?")
	check(await _wait(func() -> bool: return said.size() > 0, 8.0), "réponse à la demande impossible")
	check(mind.calls[-1][1]["intent"] == "go_place" and not mind.calls[-1][1]["slots"].has("target"), "cible inventée retirée")
	sys = fake.chat_requests()[-1]["json"]["messages"][0]["content"]
	check(sys.contains("Tu ne peux pas le faire (tu ne connais pas cet endroit)"), "réponse honnête demandée au modèle")
	mind.answer = {}

	# 5. Délai dépassé -> règles, puis réponse quand même.
	d.nlu_timeout_s = 1.0
	fake.json_mode = "hang"
	said.clear()
	var t0 := Time.get_ticks_msec()
	d.send("c'est quoi ton coin préféré ici ?")
	check(await _wait(func() -> bool: return said.size() > 0, 8.0), "réponse malgré un modèle muet pour la compréhension")
	var waited := Time.get_ticks_msec() - t0
	check(waited >= 900 and waited < 5000 and not mind.calls[-1][1].has("source"), "délai dépassé (%d ms, temps réel) -> règles" % waited)
	fake.json_mode = "ok"
	fake.json_reply = BAVARDAGE

	# 6. Réponse trop riche : 2e essai plus strict, puis repli.
	d.language.level_override = 2
	fake.replies = ["Je contemple une cascade majestueuse et scintillante.", "Je contemple une cascade majestueuse."]
	said.clear()
	var n_before: int = fake.chat_requests().size()
	d.send("il pleut sur la libellule")
	check(await _wait(func() -> bool: return said.size() > 0, 8.0), "réponse après deux refus")
	var reqs: Array = fake.chat_requests().slice(n_before)
	check(reqs.size() == 3 and str(reqs[2]["json"]["messages"][0]["content"]).contains("ta réponse précédente était trop compliquée"), "2e essai plus strict (%d requêtes)" % reqs.size())
	check(d.history[-1]["source"] == "fallback" and Language.count_words(said[0]) <= 6 and not said[0].contains("modèle"), "puis repli simplifié, sans faux avis de panne : %s" % [said])

	# 7. Le 2e essai réussit.
	fake.replies = ["Je contemple une cascade majestueuse.", "Oui, la libellule !"]
	said.clear()
	d.send("la libellule est mouillée")
	check(await _wait(func() -> bool: return said.size() > 0, 8.0), "réponse du 2e essai")
	check(said.size() > 0 and said[0] == "Oui, la libellule !" and d.history[-1]["source"] == "llm", "2e essai accepté : %s" % [said])
	check(mind.moments.any(func(m: Array) -> bool: return str(m[1]).contains("libellule") and str(m[1]).begins_with("J'ai appris")), "moment : nouveau mot appris (%s)" % [mind.moments])

	# 8. Niveau 0 : deux mots au plus.
	d.language.level_override = 0
	fake.replies = ["Coucou ! Je suis très content de te voir aujourd'hui."]
	said.clear()
	d.send("Coucou Lumi !")
	check(await _wait(func() -> bool: return said.size() > 0, 8.0), "réponse au niveau 0")
	check(said.size() > 0 and said[0] == "Coucou !", "niveau 0 : babil (%s)" % [said])

	# 9. Passage de niveau : moment noté.
	d.language.level_override = -1
	for i in int(Language.LEVEL_WORDS[1]):
		d.language.known["zz%d" % i] = {"w": "zz%d" % i, "src": "heard", "x": 0}
	d.language.exchanges = int(Language.LEVEL_EXCHANGES[1]) - 1
	d.language.reached = 0
	said.clear()
	d.send("Salut !")
	await _wait(func() -> bool: return said.size() > 0, 8.0)
	check(mind.moments.any(func(m: Array) -> bool: return str(m[1]).begins_with("Je parle un peu mieux")), "moment : passage de niveau")
	check(Language.count_words(said[0]) <= 4 if said.size() > 0 else false, "niveau 1 appliqué à la réponse (%s)" % [said])

	ev.disconnect("lumi_said", cb_said)
	ev.disconnect("thinking_changed", cb_think)
	d.queue_free()
	mind.queue_free()
	fake.queue_free()
	await process_frame


## Branchement réel : nouvelles demandes -> requêtes de l'esprit (vrai monde, vrai esprit).
func _test_mind_wiring() -> void:
	var dir := "user://lumi/test/language_mind_%d" % OS.get_process_id()
	var store := MemoryStore.new()
	check(store.open(dir + "/lumi.db"), "base temporaire ouverte (esprit)")
	var world = load("res://src/world/world.gd").new()
	root.add_child(world)
	world.build({})
	var creature = load("res://src/creature/creature.gd").new()
	world.add_child(creature)
	creature.setup(world)
	creature.teleport(world.spawn_point())
	var mind = load("res://src/mind/mind.gd").new()
	root.add_child(mind)
	mind.setup(world, creature, store)
	await physics_frames(5)
	var t := "tu pourrais aller jusqu'au nid ?"
	var nlu: Dictionary = LlmNlu.interpret('{"categorie":"demande_action","detail":"va","extrait":"nid","sentiment":0.1,"taux_certitude":0.9}', t)["nlu"]
	var out: Dictionary = mind.on_owner_message(t, nlu)
	check(out["request"] == "go_place" and out["request_ok"], "« va au nid » -> requête go_place acceptée (%s)" % [out])
	check(mind.social.pending_request(mind.now()).get("type", "") == "go_place", "requête en attente dans l'esprit")
	var o: Option = mind.option_for_request("go_place")
	check(o != null and o.type == "go_place", "l'esprit sait l'exécuter (option go_place)")
	var t2 := "va au château"
	var n2: Dictionary = LlmNlu.interpret('{"categorie":"demande_action","detail":"va","extrait":"château","sentiment":0,"taux_certitude":0.9}', t2)["nlu"]
	var out2: Dictionary = mind.on_owner_message(t2, n2)
	check(out2["request"] == "go_place" and not out2["request_ok"] and str(out2["request_why"]) != "", "lieu inconnu : refus honnête (%s)" % out2.get("request_why", ""))
	check(mind.social.pending_request(mind.now()).get("type", "") != "go_place", "requête impossible retirée")
	var n3: Dictionary = LlmNlu.interpret('{"categorie":"demande_action","detail":"viens","extrait":"","sentiment":0.2,"taux_certitude":0.9}', "tu veux bien venir ?")["nlu"]
	check(mind.on_owner_message("tu veux bien venir ?", n3)["request"] == "come_here", "« viens » du modèle -> requête come_here existante")
	mind.teardown()
	mind.queue_free()
	world.queue_free()
	store.close()
	await process_frame


## Langage « bébé » (niveau plancher 0) : pour tester la croissance des niveaux.
func _slow_language() -> Language:
	var l := Language.new()
	l.floor_level = 0
	return l
