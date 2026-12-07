extends SceneTree
## Évaluation de la compréhension (règles + modèle) et du langage qui grandit, sur un VRAI
## serveur llama-server local (API compatible OpenAI, 127.0.0.1 uniquement).
##
## godot --headless --path . -s res://tools/eval_llm_nlu.gd --url=http://127.0.0.1:PORT/v1
## Options : --llm-only (le modèle analyse aussi les phrases que les règles comprennent),
##           --no-replies (sans les réponses de Lumi par niveau), --detail (détail par phrase).
##
## Affiche : précision (intention + champs attendus), précision du seul étage « modèle »,
## faux champs, champs inventés rejetés par les garde-fous, latence moyenne et maximale ;
## puis quelques réponses de Lumi à chaque niveau de langage (0 à 4).

## [phrase, intention(s) acceptée(s), champs attendus]. Champs : name, target, word, liked, about.
## Une valeur de champ « ? » veut dire « facultatif, mais doit figurer dans la phrase s'il est donné ».
const CASES := [
	["coucou lumi !", "greeting", {}],
	["je m'appelle Camille", "owner_name", {"name": "Camille"}],
	["je m'apelle Hugo", "owner_name", {"name": "Hugo"}],
	["tu veux bien venir pres de moi stp ?", "come_here", {}],
	["viens par là mon petit", "come_here", {}],
	["allez hop, au dodo !", "sleep", {}],
	["tu pourrais aller jusqu'au nid ?", "go_place", {"target": "nid"}],
	["file a l'étang tout de suite", "go_place", {"target": "étang"}],
	["va voir le gros caillou là-bas", ["approach", "go_place"], {"target": "caillou"}],
	["approche toi de l'arbre", "approach", {"target": "arbre"}],
	["saute sur le rocher !", "jump", {"target": "?"}],
	["tu peux manger un truc stp", "eat", {}],
	["regarde moi un peu", "look", {}],
	["on fait un jeu ?", "play", {}],
	["t'as faim ou pas ?", ["ask_about_lumi", "how_are_you"], {}],
	["tu fais quoi de beau la ?", "whats_up", {}],
	["tu kiffes l'eau ?", "ask_about_lumi", {"target": "eau"}],
	["c'est quoi ton coin préféré ici ?", "ask_about_lumi", {}],
	["tu as peur du noir ?", ["ask_about_lumi", "how_are_you"], {}],
	["comment tu te sens aujourdhui", ["how_are_you", "ask_about_lumi"], {}],
	["est ce que tu te rappelles de la fleur bleue d'hier", "memory_question", {}],
	["tu te souviens quand t'es tombé dans l'eau ?", "memory_question", {}],
	["ça c'est un champignon", "teach_name", {"name": "champignon"}],
	["ici on appelle ça la clairière", ["teach_place", "teach_name"], {"name": "clairière"}],
	["une flaque c'est un petit peu d'eau par terre", "teach_word", {"word": "flaque"}],
	["bravo mon grand, t'as réussi à sauter sur la pierre !", "praise", {}],
	["t'es vraiment trop fort toi", "praise", {}],
	["non mais arrete de faire ça tout de suite", "scold", {}],
	["c'est pas bien ce que tu as fait", "scold", {}],
	["t'es nul, t'as tout cassé", "scold", {}],
	["je t'aime fort mon petit lumi", "affection", {}],
	["moi j'adore les fraises", "preference", {"target": "fraises", "liked": "oui"}],
	["j'aime pas du tout les araignées", "preference", {"target": "araignées", "liked": "non"}],
	["chui trop fatigué aujourd'hui", "owner_mood", {"word": "fatigué"}],
	["je suis super content ce soir", "owner_mood", {"word": "content"}],
	["ma journée au boulot a été nulle", "owner_mood", {}],
	["bon je vais y aller, a demain", "farewell", {}],
	["il pleut chez moi depuis ce matin", "chitchat", {}],
	["j'ai mangé des pâtes à midi", "chitchat", {}],
	["quelle heure il est chez toi ?", "question", {}],
	["pourquoi le ciel est bleu ?", "question", {}],
	["kikou lumiii ça va ou quoi", ["greeting", "how_are_you"], {}],
]

## Messages pour les réponses par niveau de langage.
const REPLY_CASES := ["Coucou Lumi, ça va ?", "Tu fais quoi en ce moment ?", "Regarde, ça c'est une fleur."]
const SNAP := {"hour": 10.5, "place": "près de l'étang", "activity": {"type": "investigate", "label_fr": "observer une fleur"},
	"dominant": [{"emotion": "curiosity", "name_fr": "curiosité", "level": 0.7}],
	"emotions": {"curiosity": 0.7, "joy": 0.5}, "needs": {"satiety": 0.6, "energy": 0.8},
	"known_names": ["fleur", "étang"], "owner_name": "Camille", "age_days": 3.0}

var url := ""
var llm_only := false
var replies := true
var verbose := false
var client: LlmClient
var _done := false
var _ok := false
var _text := ""


func _initialize() -> void:
	for a in OS.get_cmdline_args() + OS.get_cmdline_user_args():
		if a.begins_with("--url="):
			url = a.substr(6)
		elif a == "--llm-only":
			llm_only = true
		elif a == "--no-replies":
			replies = false
		elif a == "--detail":
			verbose = true
	_main.call_deferred()


func _main() -> void:
	client = LlmClient.new()
	root.add_child(client)
	if url == "" or not client.configure(url, "", LlmNlu.TIMEOUT_S):
		print("Usage : godot --headless --path . -s res://tools/eval_llm_nlu.gd --url=http://127.0.0.1:PORT/v1")
		print("(seules les adresses 127.0.0.1 / localhost sont acceptées)")
		quit(2)
		return
	client.completed.connect(func(_id: int, t: String) -> void:
		_text = t
		_ok = true
		_done = true)
	client.failed.connect(func(_id: int, why: String) -> void:
		_text = why
		_ok = false
		_done = true)
	await _eval_nlu()
	if replies:
		await _eval_replies()
	quit(0)


func _ask(msgs: Array, max_tokens: int, temperature: float, extra := {}, timeout := LlmNlu.TIMEOUT_S) -> Dictionary:
	client.configure(url, "", timeout)
	_done = false
	var t0 := Time.get_ticks_msec()
	if client.chat(msgs, max_tokens, temperature, [], extra) < 0:
		await process_frame
		return {"ok": false, "text": "requête refusée", "ms": 0}
	while not _done:
		await process_frame
	return {"ok": _ok, "text": _text, "ms": Time.get_ticks_msec() - t0}


func _eval_nlu() -> void:
	var n := 0
	var good := 0
	var llm_n := 0
	var llm_good := 0
	var false_slots := 0
	var missing_slots := 0
	var rejected := 0
	var failures := 0
	var lat: Array[int] = []
	var last := ""
	print("== Compréhension : %d phrases (%s)" % [CASES.size(), "modèle pour toutes" if llm_only else "règles d'abord"])
	for c in CASES:
		var text: String = c[0]
		var want: Array = c[1] if c[1] is Array else [c[1]]
		var exp: Dictionary = c[2]
		var rules := Nlu.parse(text)
		var res := rules
		var stage := "règles"
		if llm_only or not LlmNlu.rules_suffice(rules):
			stage = "modèle"
			var r := await _ask(LlmNlu.messages(text, last), LlmNlu.MAX_TOKENS, 0.0, {"response_format": LlmNlu.response_format()})
			lat.append(int(r["ms"]))
			if r["ok"]:
				var it := LlmNlu.interpret(str(r["text"]), text, rules)
				rejected += (it["dropped"] as Array).filter(func(k: String) -> bool: return k != "intent").size()
				if it["ok"]:
					res = it["nlu"]
				else:
					failures += 1
				if verbose:
					print("   brut : %s" % str(r["text"]).replace("\n", " ").left(220))
			else:
				failures += 1
				print("   échec de la requête : %s" % r["text"])
		var intent := str(res.get("intent", ""))
		var slots: Dictionary = res.get("slots", {})
		var ok := intent in want
		var notes: Array[String] = []
		for k in exp:
			var e := str(exp[k])
			var g := str(slots.get(k, ""))
			if e == "?":
				continue
			if g == "":
				missing_slots += 1
				ok = false
				notes.append("%s manquant" % k)
			elif not _slot_match(g, e):
				false_slots += 1
				ok = false
				notes.append("%s=« %s » (attendu « %s »)" % [k, g, e])
		for k in ["name", "target", "word"]:
			if slots.has(k) and not exp.has(k) and LlmNlu.find_span(str(slots[k]), text) == "":
				false_slots += 1
				notes.append("%s inventé" % k)
		n += 1
		good += 1 if ok else 0
		if stage == "modèle":
			llm_n += 1
			llm_good += 1 if ok else 0
		if verbose or not ok:
			print("%s [%s] « %s » -> %s %s %s" % ["OK " if ok else "RATÉ", stage, text, intent,
				JSON.stringify(_shown(slots)), ("(attendu %s ; %s)" % ["/".join(want), ", ".join(notes)]) if not ok else ""])
	print("---- Précision globale : %d/%d (%.0f %%)" % [good, n, 100.0 * good / maxf(1.0, n)])
	if llm_n > 0:
		print("---- Étage modèle : %d/%d (%.0f %%) ; règles seules : %d phrases" % [llm_good, llm_n, 100.0 * llm_good / llm_n, n - llm_n])
	print("---- Faux champs : %d ; champs manquants : %d ; champs inventés rejetés par les garde-fous : %d ; réponses inexploitables : %d" % [false_slots, missing_slots, rejected, failures])
	if lat.size() > 0:
		var tot := 0
		var mx := 0
		for v in lat:
			tot += v
			mx = maxi(mx, v)
		print("---- Latence du modèle : moyenne %d ms, max %d ms (%d requêtes)" % [tot / lat.size(), mx, lat.size()])


func _eval_replies() -> void:
	print("\n== Réponses de Lumi par niveau de langage")
	var b := PromptBuilder.new()
	b.context_tokens = 3072
	var alt_lat: Array[int] = []
	for lvl in range(0, Language.MAX_LEVEL + 1):
		var lang := Language.new()
		lang.level_override = lvl
		lang.sync_from_snapshot(SNAP)
		for msg in REPLY_CASES:
			lang.hear(msg, Nlu.parse(msg))
			# Comme dans le jeu : compréhension puis réponse, en alternance sur le même serveur.
			var u := await _ask(LlmNlu.messages(msg), LlmNlu.MAX_TOKENS, 0.0, {"response_format": LlmNlu.response_format()})
			alt_lat.append(int(u["ms"]))
			var out := ""
			var src := ""
			var ms := 0
			for attempt in 2:
				var extra := lang.prompt_section(msg, SNAP, attempt > 0, [])
				b.max_tokens = lang.max_tokens(90)
				var msgs := b.build(msg, SNAP, [], [], "Camille", {"language": extra,
					"understood": LlmNlu.describe(Nlu.parse(msg))})
				var r := await _ask(msgs, b.max_tokens, 0.7 if attempt == 0 else 0.3, {}, 30.0)
				ms += int(r["ms"])
				if not r["ok"]:
					src = "échec : " + str(r["text"])
					break
				var clean := Dialogue.clean_reply(str(r["text"]), client.last_finish_reason == "length")
				var chk := lang.check_reply(clean, msg)
				if chk["ok"]:
					out = str(chk["text"])
					src = "modèle" + (" (2e essai)" if attempt > 0 else "")
					break
				src = "refusée (%s)" % ", ".join(PackedStringArray(chk["unknown"]))
			if out == "":
				out = lang.simplify(FallbackTalk.new(7).reply(Nlu.parse(msg), SNAP, {"owner_name": "Camille"}))
				src += " -> repli"
			print("niveau %d | « %s » -> « %s » [%s, %d ms]" % [lvl, msg, out, src, ms])
	var tot := 0
	var mx := 0
	for v in alt_lat:
		tot += v
		mx = maxi(mx, v)
	print("---- Latence de compréhension en alternance avec les réponses : moyenne %d ms, max %d ms (%d requêtes)" % [tot / maxi(1, alt_lat.size()), mx, alt_lat.size()])


static func _slot_match(got: String, want: String) -> bool:
	var g := DialogueUtil.fold(got).strip_edges()
	var w := DialogueUtil.fold(want).strip_edges()
	return g == w or g.contains(w) or w.contains(g) and g.length() >= 3


static func _shown(slots: Dictionary) -> Dictionary:
	var d := {}
	for k in ["name", "target", "word", "liked", "about", "action"]:
		if slots.has(k):
			d[k] = slots[k]
	return d
