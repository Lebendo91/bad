class_name LumiTest
extends SceneTree
## Base des tests automatiques (lancés par tests/run_tests.sh).
##
## Une classe de test étend LumiTest, redéfinit run() (coroutine autorisée) et utilise check().
## Le processus se termine avec le code 0 si toutes les vérifications passent, 1 sinon.

var checks := 0
var failures := 0
var _t0 := 0


func _initialize() -> void:
	_t0 = Time.get_ticks_msec()
	_start.call_deferred()


func _start() -> void:
	# Laisse les autoloads (Log, Config, SimClock, Events) terminer leur _ready.
	await process_frame
	await run()
	var ms := Time.get_ticks_msec() - _t0
	print("[test] %d vérifications, %d échecs (%d ms)" % [checks, failures, ms])
	_silence_audio()
	for i in 3:   # le serveur audio libère au fil principal les lectures arrêtées
		await process_frame
		OS.delay_msec(30)
	quit(1 if failures > 0 else 0)


## Comme main.gd à la fermeture : un lecteur audio libéré en pleine lecture laisse son flux et sa
## lecture au serveur audio (fuites ObjectDB). On arrête tout et on laisse le fil audio les relâcher.
func _silence_audio() -> void:
	root.process_mode = Node.PROCESS_MODE_DISABLED
	var players: Array[Node] = root.find_children("*", "AudioStreamPlayer", true, false)
	players.append_array(root.find_children("*", "AudioStreamPlayer3D", true, false))
	for p in players:
		p.stop()
	if not players.is_empty():
		OS.delay_msec(60)


## À redéfinir.
func run() -> void:
	pass


func check(cond: bool, what: String) -> bool:
	checks += 1
	if not cond:
		failures += 1
		printerr("ÉCHEC : " + what)
	else:
		print("  ok : " + what)
	return cond


func check_near(a: float, b: float, tol: float, what: String) -> bool:
	return check(absf(a - b) <= tol, "%s (%.4f ≈ %.4f ± %.4f)" % [what, a, b, tol])


## Attend n images de rendu/physique.
func frames(n: int) -> void:
	for i in n:
		await process_frame


func physics_frames(n: int) -> void:
	for i in n:
		await physics_frame
