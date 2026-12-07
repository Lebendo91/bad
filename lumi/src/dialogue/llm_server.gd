class_name LlmServer
extends Node
## Serveur de langage local : lance llama-server (mode « auto »), se connecte à un serveur
## local déjà lancé (« external ») ou reste désactivé (« none »).
##
## États : idle -> starting -> ready | unavailable ; disabled (backend = none).
## Sécurité : la seule commande lancée est llama-server (chemin issu de la configuration, nom
## de fichier vérifié), avec des arguments construits ici ; écoute sur 127.0.0.1 uniquement ;
## aucun téléchargement ; le processus est tué à la fermeture.

signal state_changed(state: String, reason: String)

const PORT_MIN := 8571
const PORT_MAX := 8590
const PROBE_INTERVAL_S := 0.5
const MONITOR_INTERVAL_S := 2.0
const EXTERNAL_RETRY_S := 20.0
const MAX_ATTEMPTS := 3        ## lancements successifs si le processus s'arrête au démarrage
const MAX_RESTARTS := 2        ## relances après un arrêt inattendu en cours de session
const EXE_NAMES := ["llama-server", "llama-server.exe"]

var state := "idle"
var reason := ""
var reason_code := ""
var backend := "auto"
var base_url := ""        ## http://127.0.0.1:PORT/v1
var model_name := ""      ## champ « model » des requêtes
var exe_path := ""
var model_path := ""
var port := -1
var pid := -1
var settings := {}
var last_args := PackedStringArray()

var _probe: HTTPRequest = null
var _next_probe_ms := 0
var _deadline_ms := 0
var _attempt := 0
var _restarts := 0


## Fixe les réglages (section « llm » de Config, complétée et éventuellement surchargée).
func configure(overrides: Dictionary = {}) -> void:
	settings = DialogueUtil.llm_settings()
	for k in overrides:
		settings[k] = overrides[k]


func start() -> void:
	if settings.is_empty():
		configure()
	stop()
	_attempt = 0
	_restarts = 0
	backend = str(settings.get("backend", "auto")).to_lower()
	match backend:
		"none", "off", "disabled":
			_set_state("disabled", "désactivé dans les réglages (backend = none)", "disabled")
		"external":
			_start_external()
		_:
			backend = "auto"
			_start_auto()


func is_ready() -> bool:
	return state == "ready"


func status() -> Dictionary:
	return {"state": state, "reason": reason, "code": reason_code, "backend": backend,
		"url": base_url, "model": model_name, "pid": pid, "port": port}


## Arrête le processus lancé par Lumi (sans effet en mode external ou none).
func stop() -> void:
	_drop_probe()
	if pid > 0:
		if OS.is_process_running(pid):
			OS.kill(pid)
		DialogueUtil.log_msg("info", "llm", "llama-server arrêté (pid %d)" % pid)
	pid = -1
	if state == "starting" or state == "ready":
		_set_state("idle", "arrêté", "stopped")


func _exit_tree() -> void:
	stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if pid > 0 and OS.is_process_running(pid):
			OS.kill(pid)
			pid = -1


func _set_state(s: String, why: String, code: String) -> void:
	var changed := s != state or why != reason
	state = s
	reason = why
	reason_code = code
	if changed:
		DialogueUtil.log_msg("warn" if s == "unavailable" else "info", "llm", "%s : %s" % [s, why])
		state_changed.emit(s, why)


# --- Mode auto ---------------------------------------------------------------------------------

func _start_auto() -> void:
	exe_path = resolve_server_exe(str(settings.get("server_exe", "")))
	if exe_path == "":
		_set_state("unavailable", "llama-server introuvable (runtime/llama/) : aucun modèle de langage installé", "no_exe")
		return
	if not str(exe_path.get_file()).to_lower() in EXE_NAMES:
		_set_state("unavailable", "exécutable refusé : le fichier doit s'appeler llama-server", "bad_exe")
		return
	model_path = resolve_model(str(settings.get("model", "")))
	if model_path == "":
		_set_state("unavailable", "aucun modèle .gguf trouvé (models/) : aucun modèle de langage installé", "no_model")
		return
	_launch(PORT_MIN)


func _launch(from_port: int) -> void:
	_attempt += 1
	port = find_free_port(from_port, PORT_MAX)
	if port < 0:
		_set_state("unavailable", "aucun port libre entre %d et %d" % [PORT_MIN, PORT_MAX], "no_port")
		return
	last_args = build_args(model_path, port, settings, _attempt > 1)
	pid = OS.create_process(exe_path, last_args, false)
	if pid <= 0:
		pid = -1
		_set_state("unavailable", "impossible de lancer llama-server", "spawn_failed")
		return
	DialogueUtil.log_msg("info", "llm", "lancement (pid %d) : %s %s" % [pid, exe_path, " ".join(last_args)])
	base_url = "http://127.0.0.1:%d/v1" % port
	model_name = model_path.get_file().get_basename()
	var timeout := float(settings.get("startup_timeout_s", 180.0))
	_deadline_ms = Time.get_ticks_msec() + int(timeout * 1000.0)
	_next_probe_ms = Time.get_ticks_msec() + 300
	_set_state("starting", "chargement du modèle %s…" % model_name, "starting")


## Arguments de llama-server, construits ici (jamais à partir du texte du modèle).
static func build_args(model: String, p: int, s: Dictionary, minimal := false) -> PackedStringArray:
	var a := PackedStringArray([
		"--host", "127.0.0.1",
		"--port", str(p),
		"-m", model,
		"-c", str(clampi(int(s.get("context", 3072)), 512, 32768)),
		"-t", str(clampi(int(s.get("threads", 4)), 1, 64)),
		"-ngl", str(clampi(int(s.get("gpu_layers", 0)), 0, 999)),
	])
	if not minimal:
		# Une seule conversation à la fois ; journal du serveur à côté de celui de Lumi.
		a.append_array(["-np", "1", "--log-file", ProjectSettings.globalize_path("user://lumi/logs/llama-server.log")])
	return a


## Exécutable : réglage server_exe s'il est donné, sinon runtime/llama/llama-server(.exe).
static func resolve_server_exe(configured: String) -> String:
	var path := ""
	if configured.strip_edges() != "":
		path = DialogueUtil.resolve_runtime_path(configured.strip_edges())
	else:
		var file := "llama-server.exe" if OS.get_name() == "Windows" else "llama-server"
		path = DialogueUtil.base_runtime_dir().path_join("runtime/llama").path_join(file)
	return path if FileAccess.file_exists(path) else ""


## Modèle : réglage model s'il est donné, sinon premier .gguf (ordre alphabétique) de models/.
static func resolve_model(configured: String) -> String:
	if configured.strip_edges() != "":
		var p := DialogueUtil.resolve_runtime_path(configured.strip_edges())
		return p if p.to_lower().ends_with(".gguf") and FileAccess.file_exists(p) else ""
	var dir := DialogueUtil.base_runtime_dir().path_join("models")
	if not DirAccess.dir_exists_absolute(dir):
		return ""
	var files := Array(DirAccess.get_files_at(dir))
	files.sort()
	for f in files:
		var low := str(f).to_lower()
		if low.ends_with(".gguf") and not low.contains("mmproj"):
			return dir.path_join(f)
	return ""


static func find_free_port(from_port := PORT_MIN, to_port := PORT_MAX) -> int:
	for p in range(maxi(from_port, 1), mini(to_port, 65535) + 1):
		var srv := TCPServer.new()
		if srv.listen(p, "127.0.0.1") == OK:
			srv.stop()
			return p
	return -1


# --- Mode external -----------------------------------------------------------------------------

func _start_external() -> void:
	base_url = LlmClient.local_url(str(settings.get("external_url", "")))
	model_name = str(settings.get("external_model", ""))
	if base_url == "":
		_set_state("unavailable", "adresse externe refusée : seuls 127.0.0.1 et localhost sont autorisés", "bad_url")
		return
	_deadline_ms = Time.get_ticks_msec() + 10000
	_next_probe_ms = Time.get_ticks_msec()
	_set_state("starting", "connexion au serveur local %s…" % base_url, "starting")


# --- Surveillance ------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	match state:
		"starting":
			if backend == "auto" and pid > 0 and not OS.is_process_running(pid):
				var code := OS.get_process_exit_code(pid)
				pid = -1
				_drop_probe()
				if _attempt < MAX_ATTEMPTS:
					DialogueUtil.log_msg("warn", "llm", "llama-server s'est arrêté au démarrage (code %d) ; nouvel essai" % code)
					_launch(port + 1)
				else:
					_set_state("unavailable", "llama-server s'est arrêté au démarrage (code %d) ; voir user://lumi/logs/llama-server.log" % code, "exited")
			elif now > _deadline_ms:
				if backend == "auto":
					stop()
					_set_state("unavailable", "le modèle n'a pas fini de se charger à temps", "timeout")
				else:
					_drop_probe()
					_set_state("unavailable", "serveur local injoignable (%s)" % base_url, "unreachable")
					_next_probe_ms = now + int(EXTERNAL_RETRY_S * 1000.0)
			elif now >= _next_probe_ms and _probe == null:
				_send_probe()
		"ready":
			if backend == "auto" and now >= _next_probe_ms:
				_next_probe_ms = now + int(MONITOR_INTERVAL_S * 1000.0)
				if pid <= 0 or not OS.is_process_running(pid):
					pid = -1
					if _restarts < MAX_RESTARTS:
						_restarts += 1
						_attempt = 0
						DialogueUtil.log_msg("warn", "llm", "llama-server s'est arrêté ; relance %d/%d" % [_restarts, MAX_RESTARTS])
						_launch(PORT_MIN)
					else:
						_set_state("unavailable", "llama-server s'est arrêté plusieurs fois", "exited")
		"unavailable":
			if backend == "external" and reason_code == "unreachable" and now >= _next_probe_ms and _probe == null:
				_deadline_ms = now + 10000
				_send_probe()


func _send_probe() -> void:
	_probe = HTTPRequest.new()
	_probe.max_redirects = 0
	_probe.timeout = 3.0
	_probe.body_size_limit = 64 * 1024
	add_child(_probe)
	_probe.request_completed.connect(_on_probe.bind(_probe))
	var url := ("http://127.0.0.1:%d/health" % port) if backend == "auto" else base_url + "/models"
	if _probe.request(url) != OK:
		_drop_probe()
	_next_probe_ms = Time.get_ticks_msec() + int(PROBE_INTERVAL_S * 1000.0)


func _drop_probe() -> void:
	if _probe != null:
		_probe.cancel_request()
		_probe.queue_free()
		_probe = null


func _on_probe(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, req: HTTPRequest) -> void:
	if req != _probe:
		return
	_drop_probe()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		if state == "unavailable" and backend == "external":
			_next_probe_ms = Time.get_ticks_msec() + int(EXTERNAL_RETRY_S * 1000.0)
		return   # pas encore prêt (503 pendant le chargement) : on réessaie
	if backend == "external" and model_name == "":
		var j: Variant = JSON.parse_string(body.get_string_from_utf8())
		if j is Dictionary and j.get("data") is Array and j["data"].size() > 0 and j["data"][0] is Dictionary:
			model_name = str(j["data"][0].get("id", "")).left(120)
	if state != "ready":
		_next_probe_ms = Time.get_ticks_msec() + int(MONITOR_INTERVAL_S * 1000.0)
		_set_state("ready", "modèle prêt (%s)" % (model_name if model_name != "" else base_url), "ready")
