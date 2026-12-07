extends LumiTest
## Client et serveur de langage contre un FAUX serveur compatible OpenAI (TCPServer local) :
## format de requête, réponse, délai dépassé -> repli, refus des adresses non locales,
## mode external, mode auto avec un faux exécutable (lancement, arguments, arrêt).


class FakeLlm extends Node:
	var server := TCPServer.new()
	var port := 0
	var mode := "ok"          ## ok | hang | error | badjson
	var reply := "Bonjour Paul ! Je suis content de te voir. Et voici une troisième phrase."
	var replies: Array = []   ## réponses successives (prioritaires sur reply), consommées dans l'ordre
	var json_reply := '{"categorie":"bavardage","detail":"","extrait":"","sentiment":0,"taux_certitude":0.8}'
	var json_mode := "ok"     ## requêtes avec response_format (compréhension) : ok | hang
	var requests: Array = []
	var conns: Array = []

	func start(p: int) -> bool:
		port = p
		return server.listen(p, "127.0.0.1") == OK

	func chat_requests() -> Array:
		return requests.filter(func(r: Dictionary) -> bool: return r["path"] == "/v1/chat/completions")

	func _exit_tree() -> void:
		server.stop()

	func _process(_d: float) -> void:
		while server.is_connection_available():
			conns.append({"peer": server.take_connection(), "buf": PackedByteArray(), "done": false, "closed": false})
		for c in conns:
			_poll(c)
		conns = conns.filter(func(c: Dictionary) -> bool: return not c["closed"])

	func _poll(c: Dictionary) -> void:
		var peer: StreamPeerTCP = c["peer"]
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			c["closed"] = true
			return
		var n := peer.get_available_bytes()
		if n > 0:
			var buf: PackedByteArray = c["buf"]
			buf.append_array(peer.get_partial_data(n)[1])
			c["buf"] = buf
		if c["done"]:
			return
		var data: PackedByteArray = c["buf"]
		var he := -1
		for i in range(0, data.size() - 3):
			if data[i] == 13 and data[i + 1] == 10 and data[i + 2] == 13 and data[i + 3] == 10:
				he = i
				break
		if he < 0:
			return
		var lines := data.slice(0, he).get_string_from_utf8().split("\r\n")
		var length := 0
		for l in lines:
			if l.to_lower().begins_with("content-length:"):
				length = l.substr(15).strip_edges().to_int()
		if data.size() < he + 4 + length:
			return
		c["done"] = true
		var first := lines[0].split(" ")
		var body := data.slice(he + 4, he + 4 + length).get_string_from_utf8()
		requests.append({"method": first[0], "path": first[1], "body": body,
			"json": LlmClient.parse_json(body.to_utf8_buffer())})
		_respond(c, peer, first[1])

	func _respond(c: Dictionary, peer: StreamPeerTCP, path: String) -> void:
		var status := "200 OK"
		var body := "{}"
		if path == "/health":
			body = '{"status":"ok"}'
		elif path == "/v1/models":
			body = JSON.stringify({"object": "list", "data": [{"id": "faux-modele"}]})
		elif path == "/v1/chat/completions":
			var j: Variant = requests[-1]["json"]
			var is_json: bool = j is Dictionary and j.has("response_format")
			if mode == "hang" or (is_json and json_mode == "hang"):
				return
			elif mode == "error":
				status = "500 Internal Server Error"
				body = '{"error":{"message":"boum"}}'
			elif mode == "badjson":
				body = "pas du json"
			else:
				var content := json_reply if is_json else (str(replies.pop_front()) if replies.size() > 0 else reply)
				body = JSON.stringify({"id": "x", "object": "chat.completion", "choices": [{"index": 0,
					"message": {"role": "assistant", "content": content}, "finish_reason": "stop"}]})
		else:
			status = "404 Not Found"
		var bytes := body.to_utf8_buffer()
		var head := "HTTP/1.1 %s\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, bytes.size()]
		peer.put_data(head.to_utf8_buffer() + bytes)
		peer.disconnect_from_host()
		c["closed"] = true


var got := []


func wait_until(cond: Callable, timeout_s: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > int(timeout_s * 1000.0):
			return false
		await process_frame
		OS.delay_msec(1)
	return true


func run() -> void:
	_test_urls()
	var fake := FakeLlm.new()
	root.add_child(fake)
	var port := LlmServer.find_free_port(8591, 8640)
	check(port > 0 and fake.start(port), "faux serveur à l'écoute sur 127.0.0.1:%d" % port)
	await _test_client(fake, port)
	await _test_external(fake, port)
	await _test_dialogue(fake, port)
	if OS.get_name() != "Windows":
		await _test_auto_process(fake)
	fake.queue_free()


func _test_urls() -> void:
	check(LlmClient.local_url("http://127.0.0.1:8571/v1") == "http://127.0.0.1:8571/v1", "127.0.0.1 accepté")
	check(LlmClient.local_url("http://LOCALHOST:11434/v1/") == "http://127.0.0.1:11434/v1", "localhost normalisé vers 127.0.0.1")
	for bad in ["http://example.com/v1", "https://127.0.0.1:8080/v1", "http://127.0.0.1.evil.com/v1",
			"http://127.0.0.1@evil.com/v1", "http://evil.com#@127.0.0.1", "http://192.168.1.10:8080/v1",
			"http://0.0.0.0:8080", "http://[::1]:8080", "ftp://127.0.0.1", "http://127.0.0.1:99999",
			"http://127.0.0.1:8080/v1?x=1", "http://127.0.0.1:8080/../etc", "http://127.1:8080", ""]:
		check(LlmClient.local_url(bad) == "", "adresse refusée : %s" % bad)
	var c := LlmClient.new()
	check(not c.configure("http://example.com/v1"), "le client refuse une adresse distante")
	c.free()


func _test_client(fake: FakeLlm, port: int) -> void:
	var c := LlmClient.new()
	root.add_child(c)
	got.clear()
	c.completed.connect(func(id: int, t: String) -> void: got.append(["ok", id, t]))
	c.failed.connect(func(id: int, r: String) -> void: got.append(["fail", id, r]))
	check(c.configure("http://127.0.0.1:%d/v1" % port, "mon-modele", 5.0), "client configuré")
	var msgs := [{"role": "system", "content": "Règles"}, {"role": "user", "content": "Bonjour, ça va ?"}]
	var id := c.chat(msgs, 50, 0.5, ["\nLumi :"])
	check(id > 0 and c.is_busy(), "requête envoyée (id %d)" % id)
	check(await wait_until(func() -> bool: return got.size() > 0, 10.0), "réponse reçue")
	check(got.size() > 0 and got[0][0] == "ok" and got[0][1] == id and got[0][2] == fake.reply, "texte de la réponse transmis")
	var req: Dictionary = fake.chat_requests()[-1]
	var j: Dictionary = req["json"]
	check(req["method"] == "POST" and req["path"] == "/v1/chat/completions", "POST /v1/chat/completions")
	check(j["messages"] == msgs and int(j["max_tokens"]) == 50 and is_equal_approx(float(j["temperature"]), 0.5), "messages, max_tokens, temperature")
	check(j["stop"] == ["\nLumi :"] and j["stream"] == false and j["model"] == "mon-modele", "stop, stream=false, model")

	for m in [["error", "HTTP 500"], ["badjson", "illisible"]]:
		fake.mode = m[0]
		got.clear()
		c.chat(msgs, 20, 0.5)
		await wait_until(func() -> bool: return got.size() > 0, 10.0)
		check(got.size() > 0 and got[0][0] == "fail" and str(got[0][2]).contains(m[1]), "échec signalé (%s) : %s" % [m[0], got])

	fake.mode = "hang"
	c.configure("http://127.0.0.1:%d/v1" % port, "", 1.0)
	got.clear()
	var t0 := Time.get_ticks_msec()
	c.chat(msgs, 20, 0.5)
	await wait_until(func() -> bool: return got.size() > 0, 6.0)
	var waited := Time.get_ticks_msec() - t0
	check(got.size() > 0 and got[0][0] == "fail" and str(got[0][2]).contains("délai"), "délai dépassé -> échec (%d ms)" % waited)
	check(waited >= 900 and waited < 4000, "le délai est mesuré en temps réel")
	fake.mode = "ok"
	c.queue_free()


func _test_external(fake: FakeLlm, port: int) -> void:
	var s := LlmServer.new()
	root.add_child(s)
	s.configure({"backend": "external", "external_url": "http://example.org:%d/v1" % port})
	s.start()
	check(s.state == "unavailable" and s.reason_code == "bad_url", "mode external : adresse distante refusée (%s)" % s.reason)
	s.configure({"backend": "external", "external_url": "http://localhost:%d/v1" % port, "external_model": ""})
	s.start()
	check(await wait_until(func() -> bool: return s.is_ready(), 10.0), "mode external : prêt via /v1/models")
	check(s.model_name == "faux-modele" and s.base_url == "http://127.0.0.1:%d/v1" % port, "modèle et adresse lus (%s)" % s.model_name)
	s.configure({"backend": "auto", "server_exe": "user://inexistant/llama-server", "model": ""})
	s.start()
	check(s.state == "unavailable" and s.reason_code == "no_exe", "mode auto sans exécutable : indisponible (%s)" % s.reason)
	s.configure({"backend": "none"})
	s.start()
	check(s.state == "disabled", "mode none : désactivé")
	s.queue_free()


func _test_dialogue(fake: FakeLlm, port: int) -> void:
	var said: Array = []
	var ev: Node = root.get_node("Events")
	var cb := func(t: String) -> void: said.append(t)
	ev.connect("lumi_said", cb)
	var d := Dialogue.new()
	d.auto_start = false
	root.add_child(d)
	d.start_llm({"backend": "external", "external_url": "http://127.0.0.1:%d/v1" % port, "timeout_s": 1.5})
	check(await wait_until(func() -> bool: return d.llm_ready(), 10.0), "dialogue : modèle prêt")
	await wait_until(func() -> bool: return fake.chat_requests().size() > 0 and not d.client.is_busy(), 5.0)
	var warm: Dictionary = fake.chat_requests()[-1]["json"]
	check(int(warm["max_tokens"]) == 1, "préchauffage du cache (1 jeton)")
	d.language.level_override = 4   # langage « bavard » : 2 phrases gardées (niveaux : test_dialogue_language)
	d.send("Bonjour Lumi, je m'appelle Paul !")
	check(await wait_until(func() -> bool: return said.size() > 0, 10.0), "réponse du modèle reçue")
	check(said.size() > 0 and said[0] == "Bonjour Paul ! Je suis content de te voir.", "réponse nettoyée, 2 phrases : %s" % [said])
	var req: Dictionary = fake.chat_requests()[-1]["json"]
	var sys: String = req["messages"][0]["content"]
	check(sys.begins_with(PromptBuilder.RULES) and req["messages"][-1]["content"].contains("Paul"), "prompt complet envoyé")
	fake.mode = "hang"
	said.clear()
	var t0 := Time.get_ticks_msec()
	d.send("Tu fais quoi ?")
	check(await wait_until(func() -> bool: return said.size() > 0, 8.0), "modèle muet : Lumi répond quand même")
	check(said.size() > 0 and said[0].length() > 0 and d.history[-1]["source"] == "fallback", "repli après délai dépassé (%d ms) : %s" % [Time.get_ticks_msec() - t0, said])
	fake.mode = "ok"
	ev.disconnect("lumi_said", cb)
	d.queue_free()
	await process_frame


func _test_auto_process(fake: FakeLlm) -> void:
	var dir := ProjectSettings.globalize_path("user://lumi_test_llm")
	DirAccess.make_dir_recursive_absolute(dir.path_join("models"))
	var exe := dir.path_join("llama-server")
	var args_file := dir.path_join("args.txt")
	var model := dir.path_join("models/test-model.gguf")
	var f := FileAccess.open(model, FileAccess.WRITE)
	f.store_string("GGUF")
	f.close()
	_write_script(exe, "#!/bin/sh\nprintf '%%s\\n' \"$@\" > '%s'\nexec sleep 30\n" % args_file)
	DirAccess.remove_absolute(args_file)
	var s := LlmServer.new()
	root.add_child(s)
	s.configure({"backend": "auto", "server_exe": exe, "model": model, "threads": 2, "context": 1024,
		"gpu_layers": 0, "startup_timeout_s": 20.0})
	s.start()
	check(s.state == "starting" and s.pid > 0 and s.port >= LlmServer.PORT_MIN, "mode auto : processus lancé (pid %d, port %d)" % [s.pid, s.port])
	var health := FakeLlm.new()
	root.add_child(health)
	check(health.start(s.port), "faux /health sur le port choisi")
	check(await wait_until(func() -> bool: return s.is_ready(), 10.0), "mode auto : prêt après /health")
	await wait_until(func() -> bool: return FileAccess.file_exists(args_file), 3.0)
	var args := FileAccess.get_file_as_string(args_file).split("\n", false)
	var joined := " ".join(args)
	check(joined.contains("--host 127.0.0.1") and joined.contains("--port %d" % s.port), "arguments : hôte local et port (%s)" % joined)
	check(joined.contains("-m " + model) and joined.contains("-c 1024") and joined.contains("-t 2") and joined.contains("-ngl 0"), "arguments : modèle, contexte, fils, couches GPU")
	var pid := s.pid
	check(DirAccess.dir_exists_absolute("/proc/%d" % pid), "processus vivant avant l'arrêt")
	s.stop()
	await wait_until(func() -> bool: return not DirAccess.dir_exists_absolute("/proc/%d" % pid), 3.0)
	check(not DirAccess.dir_exists_absolute("/proc/%d" % pid), "processus tué à l'arrêt")
	# Un exécutable qui s'arrête aussitôt : nouveaux essais bornés puis « indisponible ».
	_write_script(exe, "#!/bin/sh\nexit 3\n")
	s.start()
	check(await wait_until(func() -> bool: return s.state == "unavailable", 10.0), "arrêt au démarrage -> indisponible (%s)" % s.reason)
	check(s.reason_code == "exited", "raison : processus arrêté")
	# Nom d'exécutable autre que llama-server : refusé.
	var other := dir.path_join("autre-programme")
	_write_script(other, "#!/bin/sh\nexit 0\n")
	s.configure({"backend": "auto", "server_exe": other, "model": model})
	s.start()
	check(s.state == "unavailable" and s.reason_code == "bad_exe", "exécutable au mauvais nom refusé")
	s.queue_free()
	health.queue_free()


func _write_script(path: String, content: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(content)
	f.close()
	FileAccess.set_unix_permissions(path, 0x1ED)   # 0755
