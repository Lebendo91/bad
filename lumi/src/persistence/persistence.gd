class_name Persistence
extends Node
## Chargement au démarrage et sauvegardes (contrat §7, architecture §7, ADR 0006).
##
## Démarrage (restore) : état du monde, horloge, temps écoulé depuis la dernière sauvegarde
## (temps réel, borné à [0, time/offline_cap_hours], × time_scale ; horloge système reculée → 0),
## simulation hors ligne (OfflineSim) et écriture de ses épisodes et lignes de journal marqués
## simulés. Fournit ensuite la pose de la créature et l'état de l'esprit à appliquer.
## Sauvegarde (save_all) : monde, créature, esprit (modèles appris compris), horloge et méta en
## UNE transaction ; toutes les 120 s, sur moment marquant de l'esprit (au plus toutes les 30 s)
## et à la fermeture ; copie de secours quotidienne. Émet Events.saved(ok, ms).
## Fichiers : uniquement la base ouverte par MemoryStore (sous user://lumi/).
## Les autoloads (SimClock, Config, Events, Log) sont résolus à l'exécution (scripts lancés par -s).

const VERSION := 1
const AUTOSAVE_PERIOD := 120.0
const EVENT_SAVE_GAP := 30.0
const SNAP_WORLD := "world"
const SNAP_CREATURE := "creature"
const SNAP_MIND := "mind"           ## même nom que Mind.SNAPSHOT_NAME (l'esprit s'y recharge seul)
const SNAP_CLOCK := "clock"
const SNAP_MIND_BELIEFS := "mind_beliefs"   ## même nom que Mind.BELIEFS_SNAPSHOT
## Les croyances (≈ 200 Ko de JSON) ne sont écrites qu'à une sauvegarde complète : fermeture,
## événement marquant, et une sauvegarde automatique sur FULL_EVERY. Les autres restent légères.
const FULL_EVERY := 5
const META_LAST_UNIX := "last_real_unix"
const META_SAVE_COUNT := "save_count"
const META_VERSION := "save_version"
const META_REASON := "last_save_reason"
const META_DAILY := "last_daily_backup_day"
const META_OFFLINE := "last_offline"
const DEFAULT_CAP_HOURS := 168.0

var store: MemoryStore
var world = null                    ## World (non typé, contrat §2)
var creature = null                 ## Creature
var mind = null                     ## Mind (facultatif)
var autosave_period := AUTOSAVE_PERIOD
var autosave := true
var save_count := 0
var last_save_ok := false
var last_save_ms := 0.0
var last_reason := ""
var first_launch := false
var info := {}                      ## bilan du chargement (voir restore())
var offline := {}                   ## résultat de la dernière simulation hors ligne
var creature_pose := {}             ## {pos: Vector3, heading: float} sauvegardés ({} : aucun)
var _beliefs_saved := false            ## vrai après la première écriture des croyances
var mind_state := {}                ## état de l'esprit à appliquer (après la vie hors ligne)

var _since_save := 0.0
var _event_pending := false
var _saving := false


func _init(p_store: MemoryStore = null) -> void:
	store = p_store
	name = "Persistence"


## Branche les systèmes à sauvegarder ; écoute les moments marquants de l'esprit s'il en a.
func setup(p_world, p_creature, p_mind = null) -> void:
	world = p_world
	creature = p_creature
	mind = p_mind
	if mind != null and mind.has_signal("moment") and not mind.is_connected("moment", _on_moment):
		mind.connect("moment", _on_moment)
	_since_save = 0.0


## Restaure le monde et l'horloge, calcule l'absence et la simule. À appeler après
## world.build(), avant de placer la créature et de brancher l'esprit.
## now_unix : instant réel (NAN = maintenant). Renvoie info : {first_launch, real_elapsed,
## simulated, backwards, capped, summary, save_count}.
func restore(p_world, now_unix: float = NAN) -> Dictionary:
	world = p_world
	info = {"first_launch": true, "real_elapsed": 0.0, "simulated": 0.0, "backwards": false, "capped": false,
		"summary": "", "save_count": 0}
	offline = {}
	creature_pose = {}
	mind_state = {}
	if store == null or not store.is_open():
		_log("warn", "mémoire indisponible : rien n'est restauré (et rien ne sera sauvegardé)")
		first_launch = true
		return info
	save_count = int(store.meta_get(META_SAVE_COUNT, 0))
	var last_unix: Variant = store.meta_get(META_LAST_UNIX, null)
	var world_d := store.load_snapshot(SNAP_WORLD)
	var clock_d := store.load_snapshot(SNAP_CLOCK)
	first_launch = last_unix == null and world_d.is_empty() and clock_d.is_empty()
	info["first_launch"] = first_launch
	info["save_count"] = save_count
	if first_launch:
		_log("info", "premier lancement : nouvelle mémoire")
		return info
	if world != null and not world_d.is_empty():
		world.from_save(world_d)
	creature_pose = _decode_pose(store.load_snapshot(SNAP_CREATURE))
	mind_state = store.load_snapshot(SNAP_MIND)
	if not mind_state.is_empty() and not mind_state.has("beliefs"):
		var bel := store.load_snapshot(SNAP_MIND_BELIEFS)
		if not bel.is_empty():
			mind_state["beliefs"] = bel
	var clock := _autoload("SimClock")
	if clock != null and not clock_d.is_empty():
		clock.call("from_dict", clock_d)
	var saved_t := float(clock.get("world_time")) if clock != null else float(clock_d.get("world_time", 0.0))

	var now := Time.get_unix_time_from_system() if is_nan(now_unix) else now_unix
	var cfg := _autoload("Config")
	var cap_h := float(cfg.call("get_value", "time", "offline_cap_hours")) if cfg != null else DEFAULT_CAP_HOURS
	var scale := float(cfg.call("time_scale")) if cfg != null else 1.0
	var el := elapsed_since(float(last_unix) if last_unix != null else now, now, cap_h, scale)
	info["real_elapsed"] = el["real"]
	info["simulated"] = el["sim"]
	info["backwards"] = el["backwards"]
	info["capped"] = el["capped"]
	if el["backwards"]:
		_log("warn", "l'horloge du système a reculé de %.0f s depuis la dernière sauvegarde : aucune absence simulée" % el["behind"])
	var t_end := saved_t + float(el["advance"])
	if float(el["sim"]) > 0.0:
		var sim := OfflineSim.new()
		sim.world = world
		sim.seed = seed_for(save_count, saved_t)
		sim.cap_hours = cap_h * maxf(scale, 1.0)
		var foods := OfflineSim.known_foods(mind_state, store.experiences_for("eat", -1, 300))
		offline = sim.run(t_end - float(el["sim"]), float(el["sim"]), mind_state, foods)
		if not mind_state.is_empty():
			mind_state = offline["mind_state"]
		_write_offline(offline)
		info["summary"] = offline["summary"]
		if el["capped"]:
			_log("info", "absence de %s : seules les dernières %s sont simulées" % [
				OfflineSim.duration_text(el["real"]), OfflineSim.duration_text(el["sim"])])
		_log("info", offline["summary"])
	elif world != null and float(el["advance"]) > 0.0:
		world.update_world(t_end)
	if clock != null:
		clock.call("set_world_time", t_end)
	return info


## Absence : écart réel borné à [0, cap_hours], puis × time_scale. Pure (testable).
## Renvoie {real, behind, backwards, capped, sim (temps du monde à simuler), advance (avance
## de l'horloge du monde : tout l'écart réel × échelle, pour rester à l'heure réelle)}.
static func elapsed_since(last_unix: float, now_unix: float, cap_hours: float, time_scale: float) -> Dictionary:
	var raw := now_unix - last_unix
	if is_nan(raw) or is_inf(raw):
		raw = 0.0
	var real := maxf(raw, 0.0)
	var cap := maxf(cap_hours, 0.0) * 3600.0
	var sc := maxf(time_scale, 0.0)
	return {"real": real, "behind": maxf(-raw, 0.0), "backwards": raw < 0.0, "capped": real > cap,
		"sim": minf(real, cap) * sc, "advance": real * sc}


## Graine de la vie hors ligne, tirée de la sauvegarde (déterministe).
static func seed_for(count: int, saved_world_time: float) -> int:
	return hash("%d|%.3f" % [count, saved_world_time]) & 0x7fffffff


## Place la créature à sa pose sauvegardée (sinon au nid). Une pose hors de la zone praticable,
## dans l'eau profonde ou invalide est remplacée par le point de réveil.
func apply_creature_pose(c) -> void:
	if c == null or world == null:
		return
	var p: Vector3 = world.spawn_point()
	var heading := NAN
	if not creature_pose.is_empty():
		var q: Vector3 = creature_pose["pos"]
		var b: Rect2 = world.walkable_bounds()
		if q.is_finite() and b.has_point(Vector2(q.x, q.z)) and float(world.water_depth_at(q.x, q.z)) < 0.25:
			p = Vector3(q.x, maxf(q.y, float(world.height_at(q.x, q.z))) + 0.05, q.z)
			heading = float(creature_pose.get("heading", NAN))
	c.teleport(p, heading)


## Sauvegarde complète en une transaction. Renvoie true si tout a été écrit.
func save_all(reason := "auto") -> bool:
	if _saving:
		return false
	if store == null or not store.is_open():
		_emit_saved(false, 0.0)
		return false
	_saving = true
	var t0 := Time.get_ticks_usec()
	store.flush()   # file des écritures fréquentes (sa propre transaction)
	var world_d: Dictionary = world.to_save() if world != null and world.has_method("to_save") else {}
	var full := reason != "auto" or (save_count + 1) % FULL_EVERY == 0 or not _beliefs_saved
	var mind_d: Dictionary = {}
	if mind != null and is_instance_valid(mind) and mind.has_method("to_save"):
		mind_d = mind.call("to_save", full) if mind.get_method_argument_count("to_save") >= 1 else mind.call("to_save")
	var beliefs_d: Dictionary = mind_d.get("beliefs", {})
	mind_d.erase("beliefs")
	var creature_d := _creature_state()
	var clock := _autoload("SimClock")
	var clock_d: Dictionary = clock.call("to_dict") if clock != null else {}
	var now_unix := Time.get_unix_time_from_system()
	var count := save_count + 1
	var ok := store.db.transaction(func() -> bool:
		var good := true
		if not world_d.is_empty():
			good = store.save_snapshot(SNAP_WORLD, world_d) and good
		if not creature_d.is_empty():
			good = store.save_snapshot(SNAP_CREATURE, creature_d) and good
		if not mind_d.is_empty():
			good = store.save_snapshot(SNAP_MIND, mind_d) and good
		if not beliefs_d.is_empty():
			good = store.save_snapshot(SNAP_MIND_BELIEFS, beliefs_d) and good
		if not clock_d.is_empty():
			good = store.save_snapshot(SNAP_CLOCK, clock_d) and good
		good = store.meta_set(META_LAST_UNIX, now_unix) and good
		good = store.meta_set(META_SAVE_COUNT, count) and good
		good = store.meta_set(META_VERSION, VERSION) and good
		good = store.meta_set(META_REASON, reason) and good
		return good)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	if ok:
		save_count = count
		if not beliefs_d.is_empty():
			_beliefs_saved = true
		_since_save = 0.0
		_event_pending = false
	last_save_ok = ok
	last_save_ms = ms
	last_reason = reason
	_saving = false
	if ok:
		_log("info", "sauvegarde n° %d (%s) en %.1f ms" % [count, reason, ms])
		_daily_backup(now_unix)
	else:
		_log("error", "sauvegarde (%s) en échec : %s" % [reason, store.db.last_error])
	_emit_saved(ok, ms)
	return ok


## Sauvegarde finale puis fermeture de la base (fermeture de l'application).
func shutdown() -> bool:
	var ok := save_all("fermeture")
	if store != null and store.is_open():
		store.close()
	return ok


func _process(delta: float) -> void:
	if not autosave or store == null or not store.is_open():
		return
	_since_save += delta
	if _since_save >= autosave_period or (_event_pending and _since_save >= EVENT_SAVE_GAP):
		save_all("evenement" if _event_pending and _since_save < autosave_period else "auto")


func _on_moment(_kind: String, _text: String) -> void:
	_event_pending = true


func _creature_state() -> Dictionary:
	if creature == null or not is_instance_valid(creature):
		return {}
	var p: Vector3 = creature.global_position
	return {"pos": [p.x, p.y, p.z], "heading": float(creature.rotation.y)}


static func _decode_pose(d: Dictionary) -> Dictionary:
	var a: Variant = d.get("pos")
	if not (a is Array) or a.size() < 3:
		return {}
	return {"pos": Vector3(float(a[0]), float(a[1]), float(a[2])), "heading": float(d.get("heading", NAN))}


## Épisodes et lignes de journal de l'absence, marqués simulés.
func _write_offline(r: Dictionary) -> void:
	for ep in r.get("episodes", []):
		store.add_episode(ep)
	for j in r.get("journal", []):
		store.add_journal(str(j["text"]), str(j["kind"]), true, float(j["t"]))
	store.meta_set(META_OFFLINE, {"summary": r.get("summary", ""), "t0": r.get("t0", 0.0), "t1": r.get("t1", 0.0),
		"elapsed": r.get("elapsed", 0.0), "meals": (r.get("meals", []) as Array).size(), "slept_s": r.get("slept_s", 0.0)})
	store.flush()


## Une copie de secours par jour (jour local réel), en dehors de toute transaction.
func _daily_backup(now_unix: float) -> void:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var day := int(floor((now_unix + bias * 60.0) / 86400.0))
	if int(store.meta_get(META_DAILY, -1)) == day:
		return
	if store.db.backup("quotidienne") != "":
		store.meta_set(META_DAILY, day)
		_prune()


## Élagage quotidien (après la copie de secours) : les souvenirs (épisodes, journal, concepts) sont
## gardés ; seules les traces brutes vieillissent : expériences au-delà des KEEP_EXPERIENCES plus
## récentes (le modèle d'effets garde son propre tampon), métriques de plus de KEEP_METRICS_DAYS.
const KEEP_EXPERIENCES := 20000
const KEEP_METRICS_DAYS := 60.0

func _prune() -> void:
	var n := store.prune_experiences(KEEP_EXPERIENCES)
	var limit := MemoryStore.world_now() - KEEP_METRICS_DAYS * 86400.0
	if store.db.exec("DELETE FROM metrics WHERE t < ?;", [limit]):
		n += store.db.changes()
	if n > 0:
		_log("info", "élagage quotidien : %d lignes anciennes retirées" % n)


func _emit_saved(ok: bool, ms: float) -> void:
	var ev := _autoload("Events")
	if ev != null:
		ev.emit_signal("saved", ok, ms)


static func _autoload(node_name: String) -> Node:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree) or (ml as SceneTree).root == null:
		return null
	return (ml as SceneTree).root.get_node_or_null(NodePath(node_name))


static func _log(level: String, msg: String) -> void:
	var l := _autoload("Log")
	if l != null:
		l.call(level, "sauvegarde", msg)
	else:
		print("[sauvegarde] " + msg)
