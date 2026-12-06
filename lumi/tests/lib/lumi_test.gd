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
	quit(1 if failures > 0 else 0)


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
