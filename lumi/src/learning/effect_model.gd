class_name EffectModel
extends RefCounted
## Modèle d'effets : ensemble de 3 perceptrons (graines différentes, bootstrap) qui prédit
## les 10 effets observables d'un verbe appliqué à un objet, à partir de l'entrée de Features.
##
## - predict(x) -> {mean, var, disagreement} : moyenne de l'ensemble, variance par effet,
##   désaccord = variance moyenne (incertitude épistémique : élevée loin des données vues).
## - add_sample(x, y, region) : mesure d'abord l'erreur de prédiction sur cet exemple NEUF
##   (erreur « de test » en ligne = surprise), puis le range dans le tampon de rejeu.
## - train_steps(n) : entraînement synchrone ; train_async(n) : même calcul dans
##   WorkerThreadPool sur des clones, poids échangés dans le fil principal par poll().
##
## Chaque exemple reçoit un masque bootstrap : il est vu par chaque réseau avec la
## probabilité 1 − 1/e (≈ 0,632), comme dans un tirage avec remise.

const VERSION := 1
const FORMAT := "lumi.effect_model"
const ENSEMBLE := 3
const BOOTSTRAP_P := 0.6321206   ## 1 − 1/e
const HISTORY_MAX := 1000

var input_dim := 32
var output_dim := 10
var hidden := PackedInt32Array([32, 32])
var lr := 0.01                   ## pas d'Adam (0,003 : erreur 6× plus grande à budget égal)
var batch_size := 32
var ema_alpha := 0.05            ## lissage des erreurs suivies (moyenne mobile exponentielle)
var seed := 1
var nets: Array[Mlp] = []
var buffer: ReplayBuffer
var trained_steps := 0           ## pas d'entraînement effectués (chacun = 1 lot par réseau)
var last_loss := -1.0            ## perte moyenne du dernier entraînement (exemples du tampon)
var samples_seen := 0

var error_ema := -1.0            ## erreur de prédiction lissée (globale), −1 tant que vide
var _history := PackedFloat32Array()   ## erreurs de prédiction récentes (une par exemple)
var _verb_err := {}              ## verbe -> [ema, n]
var _region_err := {}            ## région -> [ema, n]
var _rng := RandomNumberGenerator.new()

var _task_id := -1
var _job: TrainJob = null


## Travail d'entraînement : partagé par les chemins synchrone et asynchrone (mêmes calculs,
## mêmes résultats pour une même graine). Dans le chemin asynchrone, il ne touche que ses
## propres clones et sa copie du tampon ; seul l'état d'avancement passe par le Mutex.
class TrainJob extends RefCounted:
	var nets: Array[Mlp] = []
	var data: ReplayBuffer
	var steps := 0
	var lr := 0.003
	var batch_size := 32
	var seed := 0
	var mutex := Mutex.new()
	var _done_steps := 0
	var _loss := 0.0
	var _cancel := false
	var _finished := false

	func run() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed
		var pools: Array[PackedInt32Array] = []
		for k in nets.size():
			pools.append(data.indices_with_tag(1 << k))
		var loss_sum := 0.0
		var loss_n := 0
		for s in steps:
			mutex.lock()
			var stop := _cancel
			mutex.unlock()
			if stop:
				break
			for k in nets.size():
				var pool := pools[k]
				if pool.is_empty():
					continue
				var xs := []
				var ys := []
				for b in batch_size:
					var i := pool[rng.randi() % pool.size()]
					xs.append(data.get_x(i))
					ys.append(data.get_y(i))
				loss_sum += nets[k].train_batch(xs, ys, lr)
				loss_n += 1
			mutex.lock()
			_done_steps = s + 1
			_loss = loss_sum / float(maxi(loss_n, 1))
			mutex.unlock()
		mutex.lock()
		_finished = true
		mutex.unlock()

	func cancel() -> void:
		mutex.lock()
		_cancel = true
		mutex.unlock()

	func progress() -> Dictionary:
		mutex.lock()
		var d := {"done": _done_steps, "steps": steps, "loss": _loss, "finished": _finished}
		mutex.unlock()
		return d


func _init(p_seed := 1, p_hidden: Array = [32, 32], p_input := 32, p_output := 10,
		ring := 1024, reservoir := 1024) -> void:
	seed = p_seed
	hidden = PackedInt32Array(p_hidden)
	input_dim = p_input
	output_dim = p_output
	_rng.seed = p_seed
	var layers: Array = [input_dim]
	layers.append_array(Array(hidden))
	layers.append(output_dim)
	for k in ENSEMBLE:
		nets.append(Mlp.new(layers, p_seed * 7919 + k * 104729 + 17))
	buffer = ReplayBuffer.new(input_dim, output_dim, ring, reservoir, p_seed + 3)


func _notification(what: int) -> void:
	# Ne jamais libérer le modèle pendant qu'un fil de travail l'entraîne.
	if what == NOTIFICATION_PREDELETE and _task_id != -1:
		if _job:
			_job.cancel()
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1


# --- Prédiction --------------------------------------------------------------------------------

## {mean: PackedFloat32Array (10), var: PackedFloat32Array (10), disagreement: float}
func predict(x: PackedFloat32Array) -> Dictionary:
	var outs: Array[PackedFloat32Array] = []
	for n in nets:
		outs.append(n.forward(x))
	var mean := PackedFloat32Array()
	var variance := PackedFloat32Array()
	mean.resize(output_dim)
	variance.resize(output_dim)
	var k := float(outs.size())
	var dis := 0.0
	for j in output_dim:
		var m := 0.0
		for o in outs:
			m += o[j]
		m /= k
		var v := 0.0
		for o in outs:
			v += (o[j] - m) * (o[j] - m)
		v /= k
		mean[j] = m
		variance[j] = v
		dis += v
	return {"mean": mean, "var": variance, "disagreement": dis / float(output_dim)}


## Erreur quadratique moyenne de la prédiction de l'ensemble sur (x, y), sans apprendre.
func prediction_error(x: PackedFloat32Array, y: PackedFloat32Array) -> float:
	var p: PackedFloat32Array = predict(x)["mean"]
	return EffectModel.mse_of(p, y)


static func mse_of(p: PackedFloat32Array, y: PackedFloat32Array) -> float:
	var n := mini(p.size(), y.size())
	if n == 0:
		return 0.0
	var s := 0.0
	for j in n:
		s += (p[j] - y[j]) * (p[j] - y[j])
	return s / float(n)


# --- Expérience --------------------------------------------------------------------------------

## Range une expérience. Renvoie l'erreur de prédiction mesurée AVANT d'apprendre l'exemple
## (surprise). region : clé libre (ex. LearningProgress.region_key(verbe, concept)).
func add_sample(x: PackedFloat32Array, y: PackedFloat32Array, region := "") -> float:
	var err := prediction_error(x, y)
	_track(err, Features.verb_of(x), region)
	var mask := 0
	for k in ENSEMBLE:
		if _rng.randf() < BOOTSTRAP_P:
			mask |= 1 << k
	if mask == 0:
		mask = 1 << _rng.randi_range(0, ENSEMBLE - 1)
	buffer.add(x, y, mask)
	samples_seen += 1
	return err


func _track(err: float, verb: String, region: String) -> void:
	error_ema = err if error_ema < 0.0 else lerpf(error_ema, err, ema_alpha)
	_history.append(err)
	if _history.size() > HISTORY_MAX:
		_history = _history.slice(_history.size() - HISTORY_MAX)
	if verb != "":
		_verb_err[verb] = _ema_update(_verb_err.get(verb, []), err)
	if region != "":
		_region_err[region] = _ema_update(_region_err.get(region, []), err)


func _ema_update(st: Array, err: float) -> Array:
	if st.is_empty():
		return [err, 1]
	return [lerpf(float(st[0]), err, maxf(ema_alpha, 1.0 / float(int(st[1]) + 1))), int(st[1]) + 1]


## Erreurs de prédiction récentes (une par exemple, dans l'ordre d'arrivée).
func error_history() -> PackedFloat32Array:
	return _history.duplicate()


## Erreur lissée pour un verbe ; −1 si jamais essayé.
func verb_error(verb: String) -> float:
	var st: Array = _verb_err.get(verb, [])
	return float(st[0]) if not st.is_empty() else -1.0


## Erreur lissée pour une région ; −1 si inconnue.
func region_error(region: String) -> float:
	var st: Array = _region_err.get(region, [])
	return float(st[0]) if not st.is_empty() else -1.0


func region_count(region: String) -> int:
	var st: Array = _region_err.get(region, [])
	return int(st[1]) if not st.is_empty() else 0


func stats() -> Dictionary:
	var verbs := {}
	for v in _verb_err:
		verbs[v] = {"error": float(_verb_err[v][0]), "n": int(_verb_err[v][1])}
	return {"samples": samples_seen, "buffer": buffer.size(), "trained_steps": trained_steps,
		"error": error_ema, "last_loss": last_loss, "verbs": verbs, "regions": _region_err.size(),
		"training": is_training()}


# --- Entraînement ----------------------------------------------------------------------------

func _make_job(steps: int, async: bool) -> TrainJob:
	var job := TrainJob.new()
	job.steps = steps
	job.lr = lr
	job.batch_size = batch_size
	job.seed = _rng.randi()
	if async:
		for n in nets:
			job.nets.append(n.clone())
		job.data = buffer.snapshot()
	else:
		job.nets = nets
		job.data = buffer
	return job


## Entraînement synchrone (fil appelant). Renvoie la perte moyenne, ou −1 si rien à faire.
func train_steps(steps: int) -> float:
	if is_training() or buffer.size() == 0 or steps <= 0:
		return -1.0
	var job := _make_job(steps, false)
	job.run()
	trained_steps += int(job.progress()["done"])
	last_loss = float(job.progress()["loss"])
	return last_loss


## Lance un entraînement de `steps` pas dans WorkerThreadPool, sans bloquer.
## Faux si un entraînement est déjà en cours ou si le tampon est vide.
## Appeler poll() régulièrement (fil principal) pour récupérer les poids.
func train_async(steps: int) -> bool:
	if is_training() or buffer.size() == 0 or steps <= 0:
		return false
	_job = _make_job(steps, true)
	_task_id = WorkerThreadPool.add_task(_job.run, false, "LUMI : modèle d'effets")
	return true


func is_training() -> bool:
	return _task_id != -1


## Fil principal : si l'entraînement est fini, échange les poids. Vrai si un échange a eu lieu.
func poll() -> bool:
	if _task_id == -1 or not WorkerThreadPool.is_task_completed(_task_id):
		return false
	return _finish()


## Attend la fin de l'entraînement en cours (bloquant : tests, fermeture).
func wait() -> bool:
	if _task_id == -1:
		return false
	return _finish()


## Interrompt l'entraînement en cours (les pas déjà faits sont gardés).
func cancel() -> void:
	if _job:
		_job.cancel()


func training_progress() -> Dictionary:
	if _job == null:
		return {}
	return _job.progress()


func _finish() -> bool:
	WorkerThreadPool.wait_for_task_completion(_task_id)
	_task_id = -1
	var job := _job
	_job = null
	var p := job.progress()
	for k in nets.size():
		nets[k] = job.nets[k]
	trained_steps += int(p["done"])
	last_loss = float(p["loss"])
	return true


# --- Sérialisation ----------------------------------------------------------------------------

## include_buffer : sauvegarde aussi le tampon de rejeu (souvenirs d'apprentissage).
func to_dict(include_buffer := true) -> Dictionary:
	var d := {
		"format": FORMAT, "version": VERSION, "features": Features.to_dict(), "seed": seed,
		"input_dim": input_dim, "output_dim": output_dim, "hidden": Array(hidden),
		"lr": lr, "batch_size": batch_size, "ema_alpha": ema_alpha, "trained_steps": trained_steps,
		"last_loss": last_loss, "samples_seen": samples_seen, "error_ema": error_ema,
		"history": Mlp.encode_floats(_history), "verb_err": _verb_err.duplicate(true),
		"region_err": _region_err.duplicate(true), "rng_state": str(_rng.state), "nets": [],
	}
	for n in nets:
		d["nets"].append(n.to_dict())
	if include_buffer:
		d["buffer"] = buffer.to_dict()
	return d


## Renvoie null si invalide, d'une autre version ou d'un autre encodage des entrées.
static func from_dict(d: Dictionary) -> EffectModel:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return null
	if int(d.get("input_dim", 32)) == Features.INPUT_DIM and not Features.from_dict(d.get("features", {})):
		return null
	var hid: Array = []
	for h in d.get("hidden", [32, 32]):
		hid.append(int(h))
	var m := EffectModel.new(int(d.get("seed", 1)), hid, int(d.get("input_dim", 32)), int(d.get("output_dim", 10)))
	var nd: Array = d.get("nets", [])
	if nd.size() != ENSEMBLE:
		return null
	for k in ENSEMBLE:
		var net := Mlp.from_dict(nd[k])
		if net == null or net.input_size() != m.input_dim or net.output_size() != m.output_dim:
			return null
		m.nets[k] = net
	if d.has("buffer"):
		var b := ReplayBuffer.from_dict(d["buffer"])
		if b != null and b.x_dim == m.input_dim and b.y_dim == m.output_dim:
			m.buffer = b
	m.lr = float(d.get("lr", m.lr))
	m.batch_size = int(d.get("batch_size", m.batch_size))
	m.ema_alpha = float(d.get("ema_alpha", m.ema_alpha))
	m.trained_steps = int(d.get("trained_steps", 0))
	m.last_loss = float(d.get("last_loss", -1.0))
	m.samples_seen = int(d.get("samples_seen", 0))
	m.error_ema = float(d.get("error_ema", -1.0))
	m._history = Mlp.decode_floats(d.get("history", ""))
	m._verb_err = _clean_err(d.get("verb_err", {}))
	m._region_err = _clean_err(d.get("region_err", {}))
	m._rng.state = str(d.get("rng_state", "0")).to_int()
	return m


static func _clean_err(src: Dictionary) -> Dictionary:
	var out := {}
	for k in src:
		var st: Array = src[k]
		if st.size() == 2:
			out[str(k)] = [float(st[0]), int(st[1])]
	return out
