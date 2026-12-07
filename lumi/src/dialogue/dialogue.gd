class_name Dialogue
extends Node
## Conversation avec le propriétaire.
##
## send(text) : compréhension en deux étages -> store.add_message -> esprit (on_owner_message)
## -> réponse du modèle local ou du repli honnête -> Events.lumi_said, speech_started /
## speech_finished. Rien n'est bloquant : Lumi continue de vivre pendant que la réponse se
## prépare (Events.thinking_changed).
##
## Compréhension : Nlu (règles) d'abord ; si les règles ne suffisent pas et que le modèle est
## prêt, LlmNlu (sortie JSON contrainte, délai court, garde-fous), sinon repli sur les règles.
## Réponse : le prompt impose le niveau de langage (Language) ; la réponse est coupée à la
## longueur du niveau et refusée si elle contient trop de mots inconnus (2e essai plus strict,
## puis repli). Le repli passe par Language.simplify.
##
## Dépendances faibles (toutes facultatives) :
##   mind.get_snapshot() -> Dictionary, mind.on_owner_message(text, intent)
##   store.add_message(role, text, intent), store.recent_messages(n) -> [{role, text, …}]
##   memory_provider.call(query: String, n: int) -> Array[String]

signal replied(text: String, source: String)          ## source : "llm" ou "fallback"
signal llm_state_changed(state: String, reason: String)

const MAX_INPUT_CHARS := 500
const HISTORY_KEEP := 60
const PROMPT_HISTORY := 6
const PROMPT_MEMORIES := 4
const WAIT_READY_S := 12.0
const STOP := ["\nPropriétaire", "\nLumi :", "\nLumi:", "<|im_end|>"]

var mind: Object = null
var store: Object = null
var memory_provider := Callable()
var auto_start := true                       ## lance le serveur de langage dans _ready
var fallback_delay := Vector2(0.35, 0.8)     ## « réflexion » simulée du repli (secondes)
var history: Array[Dictionary] = []          ## [{role: "owner"|"lumi", text, source}]
var owner_name := ""                         ## prénom appris pendant la session (NLU)
var settings := {}
var server: LlmServer
var client: LlmClient
var builder := PromptBuilder.new()
var fallback := FallbackTalk.new()
var language := Language.new()
var use_llm_nlu := true                      ## second étage de compréhension par le modèle
var nlu_timeout_s := LlmNlu.TIMEOUT_S
var last_understanding := {}                 ## dernier résultat de compréhension (diagnostic, tests)

var _serial := 0
var _pending := {}          ## {serial, text, nlu, rules, stage: "understand"|"reply", attempt, mind, avoid}
var _pending_id := -1
var _wait_ready_until := 0
var _thinking := false
var _speaking := false
var _speech_token := 0
var _warming := false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	server = LlmServer.new()
	server.name = "LlmServer"
	add_child(server)
	client = LlmClient.new()
	client.name = "LlmClient"
	add_child(client)
	server.state_changed.connect(_on_server_state)
	client.completed.connect(_on_llm_completed)
	client.failed.connect(_on_llm_failed)
	if auto_start:
		start_llm()


## Branche l'esprit, la mémoire et le fournisseur de souvenirs (tous facultatifs).
func setup(p_mind: Object = null, p_store: Object = null, p_memory_provider := Callable()) -> void:
	mind = p_mind
	store = p_store
	memory_provider = p_memory_provider
	if mind != null and is_instance_valid(mind) and mind.has_signal("wonder") and not mind.is_connected("wonder", _on_wonder):
		mind.connect("wonder", _on_wonder)
	language.load_from(store)
	language.sync_from_snapshot(_snapshot())
	if store != null and store.has_method("recent_messages"):
		var arr: Variant = store.call("recent_messages", 16)
		if arr is Array:
			history.clear()
			for m in arr:
				if m is Dictionary and str(m.get("role", "")) in ["owner", "lumi"]:
					history.append({"role": str(m["role"]), "text": str(m.get("text", "")), "source": "memory"})


## (Re)lance le serveur de langage avec les réglages de Config, éventuellement surchargés.
func start_llm(overrides: Dictionary = {}) -> void:
	server.configure(overrides)
	settings = server.settings
	server.start()


func llm_ready() -> bool:
	return server != null and server.is_ready()


func llm_status() -> Dictionary:
	return server.status() if server else {}


func is_thinking() -> bool:
	return _thinking


func is_speaking() -> bool:
	return _speaking


func get_history(n := 30) -> Array[Dictionary]:
	return history.slice(maxi(0, history.size() - n))


## Message du propriétaire. Retourne immédiatement ; la réponse arrive par signaux.
func send(text: String) -> void:
	var t := DialogueUtil.clean_line(text, MAX_INPUT_CHARS)
	if t.is_empty():
		return
	var rules := Nlu.parse(t)
	DialogueUtil.emit_event("owner_message", [t])
	var last_lumi := ""
	for i in range(history.size() - 1, -1, -1):
		if history[i]["role"] == "lumi":
			last_lumi = str(history[i]["text"])
			break
	history.append({"role": "owner", "text": t, "source": "owner"})
	_trim_history()
	_serial += 1
	_pending = {"serial": _serial, "text": t, "nlu": rules, "rules": rules, "stage": "understand", "attempt": 0}
	_wait_ready_until = 0
	_set_thinking(true)
	if _warming or client.is_busy():
		client.cancel()
		_warming = false
	if use_llm_nlu and server.is_ready() and not LlmNlu.rules_suffice(rules):
		_ask_nlu(t, last_lumi)
	else:
		_understood(rules)


## Second étage : requête courte au modèle, sortie JSON imposée.
func _ask_nlu(t: String, last_lumi: String) -> void:
	client.configure(server.base_url, server.model_name, minf(nlu_timeout_s, float(settings.get("timeout_s", 60.0))))
	_pending["t_nlu"] = Time.get_ticks_msec()
	_pending_id = client.chat(LlmNlu.messages(t, last_lumi), LlmNlu.MAX_TOKENS, 0.0, [],
		{"response_format": LlmNlu.response_format()})
	if _pending_id < 0:
		_understood(_pending["rules"])


## Le message est compris (par les règles ou le modèle) : mémoire, esprit, lexique, puis réponse.
## Lumi pose d'elle-même une question (objet inconnu, prénom) : à voix haute, sans attendre.
func _on_wonder(info: Dictionary) -> void:
	if not _pending.is_empty() or _speaking:
		return
	var label := str(info.get("label", ""))
	var text := ""
	if str(info.get("kind", "")) == "owner_name":
		text = ["Au fait, comment tu t'appelles ?", "Dis-moi, quel est ton prénom ?"][randi() % 2]
	else:
		text = ["Oh, %s ! Qu'est-ce que c'est ?", "Dis, %s… tu sais ce que c'est ?",
			"Regarde, %s ! Ça s'appelle comment ?", "Je vois %s. C'est quoi, ça ?"][randi() % 4] % label
	_deliver(text, "wonder")


## Réponse courte à une question de Lumi (« une pomme », « Paul ») : c'est un nom enseigné.
func _answer_to_question(nlu: Dictionary, text: String) -> Dictionary:
	if mind == null or not is_instance_valid(mind) or not mind.has_method("open_question"):
		return nlu
	var q := str(mind.call("open_question"))
	if q == "" or not str(nlu.get("intent", "unknown")) in ["unknown", "chitchat"]:
		return nlu
	var ws := Nlu.tokenize(text).filter(func(t: Dictionary) -> bool: return not str(t["t"]).begins_with("|"))
	if ws.is_empty() or ws.size() > 4 or text.contains("?"):
		return nlu
	var words: Array = []
	for t in ws:
		if not str(t["t"]) in Nlu.ARTICLES + ["c", "est", "un", "une", "ca", "s", "appelle"]:
			words.append(text.substr(int(t["s"]), int(t["e"]) - int(t["s"])))
	if words.is_empty():
		return nlu
	var name := " ".join(PackedStringArray(words))
	var out := nlu.duplicate(true)
	out["slots"] = {"name": name if q == "owner_name" else name.to_lower(), "article": ""}
	out["name"] = out["slots"]["name"]
	out["intent"] = "owner_name" if q == "owner_name" else "teach_name"
	out["intents"] = [out["intent"]]
	if q == "owner_name":
		out["slots"]["name"] = DialogueUtil.capitalize_first(name)
		out["name"] = out["slots"]["name"]
	return out


func _understood(nlu: Dictionary) -> void:
	var t := str(_pending["text"])
	nlu = _answer_to_question(nlu, t)
	_pending["nlu"] = nlu
	_pending["stage"] = "reply"
	_pending_id = -1
	last_understanding = nlu
	if nlu["intent"] == "owner_name":
		owner_name = str(nlu["slots"].get("name", ""))
	_call(store, "add_message", ["owner", t, nlu])
	var res: Variant = null
	if mind != null and is_instance_valid(mind) and mind.has_method("on_owner_message"):
		res = mind.call("on_owner_message", t, nlu)
	_pending["mind"] = res if res is Dictionary else {}
	_learn_words(t, nlu)
	if server.is_ready():
		_ask_llm()
	elif server.state == "starting":
		_wait_ready_until = Time.get_ticks_msec() + int(WAIT_READY_S * 1000.0)
	else:
		_fallback_after_delay(_serial)


## Lexique : mots entendus, noms enseignés, noms appris par l'esprit ; moments du journal.
func _learn_words(t: String, nlu: Dictionary) -> void:
	language.sync_from_snapshot(_snapshot())
	var r := language.hear(t, nlu)
	var words: Array = r["new_words"]
	if words.size() == 1:
		_moment(Journal.KIND_LEARNED, "J'ai appris un nouveau mot : « %s »" % words[0], 0.4)
	elif words.size() > 1:
		var q := PackedStringArray(words.slice(0, 4).map(func(w: String) -> String: return "« %s »" % w))
		_moment(Journal.KIND_LEARNED, "J'ai appris de nouveaux mots : " + ", ".join(q), 0.4)
	if int(r["level_up"]) >= 0:
		_moment(Journal.KIND_LEARNED, "Je parle un peu mieux : maintenant, je %s." % Language.LEVEL_NAMES[int(r["level_up"])], 0.8)
	language.save_to(store)


func _moment(kind: String, text: String, importance: float) -> void:
	if mind != null and is_instance_valid(mind) and mind.has_method("note_moment"):
		mind.call("note_moment", kind, text, importance)
	elif store != null and is_instance_valid(store) and store.has_method("add_journal"):
		store.call("add_journal", text, kind)


func _process(_delta: float) -> void:
	if _wait_ready_until > 0 and _pending.size() > 0:
		if server.is_ready():
			_wait_ready_until = 0
			_ask_llm()
		elif Time.get_ticks_msec() > _wait_ready_until or server.state in ["unavailable", "disabled", "idle"]:
			_wait_ready_until = 0
			_reply_fallback(int(_pending["serial"]))


func _ask_llm() -> void:
	var snap := _snapshot()
	var text := str(_pending["text"])
	var attempt := int(_pending.get("attempt", 0))
	builder.context_tokens = int(settings.get("context", 3072))
	builder.max_tokens = language.max_tokens(int(settings.get("max_tokens", 90)))
	builder.history_size = PROMPT_HISTORY
	var prior := history.slice(0, history.size() - 1)   # sans le message courant
	var extra := {"understood": LlmNlu.describe(_pending["nlu"]), "note": _request_note(),
		"language": language.prompt_section(text, snap, attempt > 0, _pending.get("avoid", []))}
	var msgs := builder.build(text, snap, _memories(text, PROMPT_MEMORIES), prior, _owner(snap), extra)
	client.configure(server.base_url, server.model_name, float(settings.get("timeout_s", 60.0)))
	var temp := float(settings.get("temperature", 0.75)) if attempt == 0 else 0.3
	_pending_id = client.chat(msgs, builder.max_tokens, temp, STOP)
	if _pending_id < 0:
		_reply_fallback(int(_pending["serial"]))


## Ce que l'esprit fait de la demande, dit honnêtement (pour le prompt et le repli).
func _request_note() -> String:
	var m: Dictionary = _pending.get("mind", {})
	var it := str(_pending["nlu"].get("intent", ""))
	if it == "request":
		return "Tu ne sais pas encore faire ce qu'il te demande : dis-le simplement."
	if str(m.get("request", "")) == "" or not m.has("request_ok"):
		return ""
	if bool(m["request_ok"]) and bool(m.get("request_search", false)):
		return "Tu ne sais pas encore où c'est : tu pars le chercher."
	if bool(m["request_ok"]):
		return "Tu vas essayer de le faire tout de suite."
	return "Tu ne peux pas le faire (%s) : dis-le simplement, sans inventer." % str(m.get("request_why", "tu ne sais pas encore"))


func _on_llm_completed(id: int, text: String) -> void:
	if _warming:
		_warming = false
		return
	if id != _pending_id or _pending.is_empty():
		return
	if _pending["stage"] == "understand":
		var r := LlmNlu.interpret(text, str(_pending["text"]), _pending["rules"])
		if not r["ok"]:
			DialogueUtil.log_msg("info", "dialogue", "compréhension illisible : règles")
		elif not (r["dropped"] as Array).is_empty():
			DialogueUtil.log_msg("info", "dialogue", "champs inventés retirés : %s" % [r["dropped"]])
		_understood(r["nlu"])
		return
	var clean := clean_reply(text, client.last_finish_reason == "length")
	if clean.is_empty():
		DialogueUtil.log_msg("info", "dialogue", "réponse vide du modèle : repli")
		_reply_fallback(int(_pending["serial"]))
		return
	var chk := language.check_reply(clean, str(_pending["text"]))
	if chk["ok"] and _contradicts_request(str(chk["text"])):
		DialogueUtil.log_msg("info", "dialogue", "réponse qui promet ce que l'esprit ne fera pas : remplacée")
		_pending["model_ok"] = true
		_reply_fallback(int(_pending["serial"]))
	elif chk["ok"]:
		_deliver(str(chk["text"]), "llm")
	elif int(_pending.get("attempt", 0)) == 0:
		DialogueUtil.log_msg("info", "dialogue", "réponse trop riche pour le niveau %d (%s) : nouvel essai" % [language.level(), ", ".join(PackedStringArray(chk["unknown"]))])
		_pending["attempt"] = 1
		_pending["avoid"] = chk["unknown"]
		_ask_llm()
	else:
		DialogueUtil.log_msg("info", "dialogue", "réponse encore trop riche : repli")
		_pending["model_ok"] = true   # le modèle répond : pas d'avis de panne
		_reply_fallback(int(_pending["serial"]))


func _on_llm_failed(id: int, why: String) -> void:
	if _warming:
		_warming = false
		return
	if id != _pending_id or _pending.is_empty():
		return
	if _pending["stage"] == "understand":
		DialogueUtil.log_msg("info", "dialogue", "compréhension par le modèle impossible (%s) : règles" % why)
		_understood(_pending["rules"])
		return
	DialogueUtil.log_msg("warn", "dialogue", "modèle indisponible (%s) : repli" % why)
	_reply_fallback(int(_pending["serial"]))


func _fallback_after_delay(serial: int) -> void:
	var delay := _rng.randf_range(fallback_delay.x, fallback_delay.y)
	get_tree().create_timer(delay).timeout.connect(_reply_fallback.bind(serial))


func _reply_fallback(serial: int) -> void:
	if _pending.is_empty() or int(_pending["serial"]) != serial or _pending["stage"] != "reply":
		return
	var nlu: Dictionary = _pending["nlu"].duplicate()
	nlu["intent"] = LlmNlu.fallback_intent(nlu)
	var snap := _snapshot()
	var mems: Array = []
	if nlu["intent"] == "memory_question":
		mems = _memories(str(_pending["text"]), 2)
	var ctx := {"owner_name": _owner(snap), "memories": mems, "llm_status": ""}
	var core := fallback.reply(nlu, snap, ctx)
	var m: Dictionary = _pending.get("mind", {})
	if str(_pending["nlu"].get("intent", "")) == "request":
		core = "Je ne sais pas faire ça."
	elif m.has("request_ok") and not bool(m["request_ok"]):
		core = {"go_place": "Je ne sais pas où c'est.", "approach": "Je ne vois pas ça.",
			"jump": "Je ne vois rien pour sauter.", "eat": "Je ne sais pas quoi manger."}.get(str(m.get("request", "")), "Je ne sais pas faire ça.")
	elif bool(m.get("request_search", false)):
		core = "Je ne sais pas où c'est, mais je cherche !"
	var text := language.simplify(core)
	var notice := "" if _pending.get("model_ok", false) else fallback.take_notice(_fallback_status())
	if notice != "":
		text += " " + notice
	_deliver(text, "fallback")


## Le modèle promet-il une action que l'esprit ne fera pas ? (« ok, j'y vais » alors que le lieu est inconnu)
func _contradicts_request(reply: String) -> bool:
	var m: Dictionary = _pending.get("mind", {})
	var refused := (m.has("request_ok") and not bool(m["request_ok"])) or str(_pending["nlu"].get("intent", "")) == "request"
	if not refused:
		return false
	var f := " %s " % DialogueUtil.fold(reply)
	for neg in [" pas ", " ne sais ", " sais pas ", " peux pas ", " connais pas ", " impossible ", " non "]:
		if f.contains(neg):
			return false
	return true


func _fallback_status() -> String:
	if server == null:
		return "missing"
	if server.state == "disabled":
		return "disabled"
	if server.reason_code in ["no_exe", "no_model"]:
		return "missing"
	if server.state == "starting":
		return ""
	return "error"


func _deliver(text: String, source: String) -> void:
	_pending = {}
	_pending_id = -1
	_set_thinking(false)
	history.append({"role": "lumi", "text": text, "source": source})
	_trim_history()
	_call(store, "add_message", ["lumi", text, {"intent": "reply", "source": source}])
	replied.emit(text, source)
	DialogueUtil.emit_event("lumi_said", [text])
	_start_speech(text)


func _start_speech(text: String) -> void:
	if _speaking:
		DialogueUtil.emit_event("speech_finished")
	_speech_token += 1
	var token := _speech_token
	var dur := Babble.estimate_duration(text)
	_speaking = true
	DialogueUtil.emit_event("speech_started", [text, dur])
	get_tree().create_timer(dur).timeout.connect(_end_speech.bind(token))


func _end_speech(token: int) -> void:
	if token == _speech_token and _speaking:
		_speaking = false
		DialogueUtil.emit_event("speech_finished")


func _set_thinking(on: bool) -> void:
	if on == _thinking:
		return
	_thinking = on
	DialogueUtil.emit_event("thinking_changed", [on])


func _on_server_state(s: String, why: String) -> void:
	llm_state_changed.emit(s, why)
	if s == "ready" and not client.is_busy() and _pending.is_empty():
		# Préchauffage : remplit le cache de llama-server avec le préfixe fixe du prompt.
		client.configure(server.base_url, server.model_name, 120.0)
		_warming = client.chat(PromptBuilder.warmup_messages(), 1, 0.0) >= 0


func _snapshot() -> Dictionary:
	if mind != null and is_instance_valid(mind) and mind.has_method("get_snapshot"):
		var s: Variant = mind.call("get_snapshot")
		if s is Dictionary:
			return s
	return {}


func _owner(snap: Dictionary) -> String:
	var n := SnapshotView.owner_name(snap)
	return n if n != "" else owner_name


func _memories(query: String, n: int) -> Array[String]:
	var out: Array[String] = []
	if not memory_provider.is_valid():
		return out
	var r: Variant = memory_provider.call(query, n)
	if r is Array:
		for m in r:
			var t := DialogueUtil.clean_line(str(m), PromptBuilder.MAX_MEMORY_CHARS)
			if t != "" and not t in out:
				out.append(t)
			if out.size() >= n:
				break
	return out


func _trim_history() -> void:
	while history.size() > HISTORY_KEEP:
		history.pop_front()


static func _call(obj: Object, method: String, args: Array) -> void:
	if obj != null and is_instance_valid(obj) and obj.has_method(method):
		obj.callv(method, args)


# --- Nettoyage de la sortie du modèle -------------------------------------------------------------

static var _re_think := RegEx.create_from_string("(?s)<think>.*?</think>")
static var _re_tokens := RegEx.create_from_string("<\\|[^|>]*\\|>|</?s>")
static var _re_stage := RegEx.create_from_string("\\*[^*\\n]{0,60}\\*|\\([^()\\n]{0,40}\\)|\\[[^\\[\\]\\n]{0,40}\\]")
static var _re_label := RegEx.create_from_string("^\\s*\\**\\s*(lumi|LUMI|Lumi)\\s*\\**\\s*[:：-]\\s*")


## Texte du modèle -> réplique affichable : sans balises de réflexion, emoji, astérisques ni
## didascalies, sans nom devant, au plus 2 phrases et 240 caractères.
## truncated : la génération a été coupée (finish_reason = "length").
static func clean_reply(raw: String, truncated := false, max_sentences := 2, max_chars := 240) -> String:
	var t := _re_think.sub(raw, "", true)
	var open := t.find("<think>")
	if open >= 0:
		t = t.left(open)
	t = _re_tokens.sub(t, "", true)
	t = _re_stage.sub(t, "", true)
	var out := ""
	for ch in t:
		var c := ch.unicode_at(0)
		if c < 32:
			out += " "
		elif not _is_symbol(c) and not ch in "*#_`~|<>":
			out += ch
	t = out
	while t.contains("  "):
		t = t.replace("  ", " ")
	t = _re_label.sub(t.strip_edges(), "", false).strip_edges()
	for q in ["\"", "«", "»", "“", "”"]:
		t = t.trim_prefix(q).trim_suffix(q).strip_edges()
	t = t.replace(" ,", ",").replace(" .", ".")
	t = _first_sentences(t, max_sentences, truncated)
	if t.length() > max_chars:
		var cut := t.left(max_chars)
		var sp := cut.rfind(" ")
		t = (cut.left(sp) if sp > 0 else cut).strip_edges().trim_suffix(",") + "…"
	return t.strip_edges()


static func _is_symbol(c: int) -> bool:
	return (c >= 0x1F000 and c <= 0x1FAFF) or (c >= 0x2600 and c <= 0x27BF) \
		or (c >= 0x2B00 and c <= 0x2BFF) or (c >= 0x2190 and c <= 0x21FF) \
		or (c >= 0x2300 and c <= 0x23FF) or (c >= 0x25A0 and c <= 0x25FF) \
		or (c >= 0xE000 and c <= 0xF8FF) or c == 0xFE0F or c == 0x200D or c == 0x20E3


static func _first_sentences(t: String, n: int, truncated: bool) -> String:
	var count := 0
	var last_end := -1
	var i := 0
	var size := t.length()
	while i < size:
		if t[i] in ".!?…":
			var j := i + 1
			while j < size and t[j] in ".!?…»\")":
				j += 1
			if j >= size or t[j] == " ":
				count += 1
				last_end = j
				if count >= n:
					return t.left(j).strip_edges()
			i = j
			continue
		i += 1
	if truncated and last_end > 0 and last_end < size:
		return t.left(last_end).strip_edges()   # dernière phrase inachevée : on l'enlève
	if truncated and last_end < 0 and t != "":
		return t.strip_edges().trim_suffix(",") + "…"
	return t
