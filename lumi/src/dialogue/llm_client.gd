class_name LlmClient
extends Node
## Client du serveur de langage local (API compatible OpenAI : POST /v1/chat/completions).
##
## Non bloquant (HTTPRequest), une requête à la fois, délai mesuré en temps réel.
## Sécurité : seules les adresses http://127.0.0.1 et http://localhost sont acceptées ;
## pas de redirection suivie ; taille de réponse bornée ; le texte reçu n'est jamais exécuté.

signal completed(request_id: int, text: String)
signal failed(request_id: int, reason: String)

const MAX_RESPONSE_BYTES := 512 * 1024
const EXTRA_KEYS := ["response_format", "top_p", "seed"]   ## champs facultatifs acceptés par chat()

var base_url := ""            ## http://127.0.0.1:PORT/v1 (validée)
var model := "local"
var timeout_s := 60.0
var last_body := {}           ## dernier corps envoyé (diagnostic et tests)
var last_finish_reason := ""

var _http: HTTPRequest = null
var _next_id := 0
var _active_id := -1
var _deadline_ms := 0


## Valide et retient l'adresse du serveur. Renvoie false (et n'accepte rien) si elle n'est pas locale.
func configure(url: String, model_name := "", timeout := 60.0) -> bool:
	base_url = local_url(url)
	model = model_name if model_name != "" else "local"
	timeout_s = clampf(timeout, 1.0, 600.0)
	if base_url == "":
		DialogueUtil.log_msg("warn", "llm", "adresse refusée (seuls 127.0.0.1 et localhost sont permis) : %s" % url.left(80))
	return base_url != ""


func is_busy() -> bool:
	return _active_id >= 0


## Envoie une conversation. Renvoie l'identifiant de la requête (completed/failed suivront),
## ou −1 si elle est refusée (failed est alors émis au prochain tour).
## extra : champs supplémentaires du corps, limités à EXTRA_KEYS (ex. response_format).
func chat(messages: Array, max_tokens := 90, temperature := 0.7, stop: Array = [], extra: Dictionary = {}) -> int:
	cancel()
	_next_id += 1
	var id := _next_id
	if base_url == "":
		_fail_later(id, "aucune adresse locale valide")
		return -1
	var body := {
		"model": model,
		"messages": messages,
		"max_tokens": clampi(max_tokens, 1, 2048),
		"temperature": clampf(temperature, 0.0, 2.0),
		"stream": false,
	}
	if stop.size() > 0:
		body["stop"] = stop
	for k in extra:
		if str(k) in EXTRA_KEYS:
			body[str(k)] = extra[k]
	last_body = body
	_http = HTTPRequest.new()
	_http.max_redirects = 0
	_http.body_size_limit = MAX_RESPONSE_BYTES
	_http.timeout = 0.0   # le délai est mesuré ici en temps réel (voir _process)
	add_child(_http)
	_http.request_completed.connect(_on_completed.bind(id, _http))
	var err := _http.request(base_url + "/chat/completions",
		["Content-Type: application/json", "Accept: application/json"],
		HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		_drop_http()
		_fail_later(id, "requête impossible (%s)" % error_string(err))
		return -1
	_active_id = id
	_deadline_ms = Time.get_ticks_msec() + int(timeout_s * 1000.0)
	return id


func cancel() -> void:
	_active_id = -1
	_drop_http()


func _drop_http() -> void:
	if _http != null:
		_http.cancel_request()
		_http.queue_free()
		_http = null


func _fail_later(id: int, reason: String) -> void:
	(func() -> void: failed.emit(id, reason)).call_deferred()


func _process(_delta: float) -> void:
	if _active_id >= 0 and Time.get_ticks_msec() > _deadline_ms:
		var id := _active_id
		cancel()
		failed.emit(id, "délai dépassé (%d s)" % int(timeout_s))


func _on_completed(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray,
		id: int, http: HTTPRequest) -> void:
	if http == _http:
		_http = null
	http.queue_free()
	if id != _active_id:
		return   # requête annulée ou remplacée
	_active_id = -1
	if result != HTTPRequest.RESULT_SUCCESS:
		failed.emit(id, "connexion impossible (code %d)" % result)
		return
	var parsed := parse_response(body)
	if code != 200:
		failed.emit(id, "réponse HTTP %d %s" % [code, str(parsed.get("error", ""))])
		return
	if not parsed.get("ok", false):
		failed.emit(id, str(parsed.get("error", "réponse illisible")))
		return
	last_finish_reason = str(parsed.get("finish_reason", ""))
	completed.emit(id, str(parsed["text"]))


## Lit une réponse /chat/completions : {ok, text, finish_reason} ou {ok: false, error}.
static func parse_response(body: PackedByteArray) -> Dictionary:
	var j: Variant = parse_json(body)
	if not j is Dictionary:
		return {"ok": false, "error": "réponse illisible"}
	if j.has("error"):
		var e: Variant = j["error"]
		var msg: String = str(e.get("message", "erreur")) if e is Dictionary else str(e)
		return {"ok": false, "error": msg.left(160)}
	var choices: Variant = j.get("choices")
	if choices is Array and choices.size() > 0 and choices[0] is Dictionary:
		var c0: Dictionary = choices[0]
		var content: Variant = null
		if c0.get("message") is Dictionary:
			content = c0["message"].get("content")
		elif c0.has("text"):
			content = c0["text"]
		if content is String:
			var fr: Variant = c0.get("finish_reason")
			return {"ok": true, "text": content, "finish_reason": fr if fr is String else ""}
	return {"ok": false, "error": "réponse sans texte"}


## JSON -> Variant (null si invalide), sans message d'erreur dans la console.
static func parse_json(body: PackedByteArray) -> Variant:
	var json := JSON.new()
	if json.parse(body.get_string_from_utf8()) != OK:
		return null
	return json.data


## Normalise une adresse locale : « http://127.0.0.1:PORT/chemin » ou "" si elle est refusée.
## Refuse : autre schéma que http, hôte autre que 127.0.0.1/localhost, identifiants (@),
## requête (?), fragment (#), « .. » et caractères inattendus dans le chemin.
static func local_url(url: String) -> String:
	var u := url.strip_edges()
	if not u.to_lower().begins_with("http://"):
		return ""
	var rest := u.substr(7)
	var slash := rest.find("/")
	var authority := rest if slash < 0 else rest.left(slash)
	var path := "" if slash < 0 else rest.substr(slash)
	if authority.is_empty() or authority.contains("@"):
		return ""
	var host := authority
	var port := 80
	var colon := authority.rfind(":")
	if colon >= 0:
		host = authority.left(colon)
		var ps := authority.substr(colon + 1)
		if ps.is_empty() or not ps.is_valid_int() or ps.begins_with("+") or ps.begins_with("-"):
			return ""
		port = ps.to_int()
		if port < 1 or port > 65535:
			return ""
	host = host.to_lower()
	if host != "127.0.0.1" and host != "localhost":
		return ""
	for ch in path:
		var c := ch.unicode_at(0)
		var ok := (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or ch in "/-._~"
		if not ok:
			return ""
	if path.contains(".."):
		return ""
	while path.ends_with("/"):
		path = path.left(-1)
	return "http://127.0.0.1:%d%s" % [port, path]
