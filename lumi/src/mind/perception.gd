class_name Perception
extends RefCounted
## Sens de Lumi, échantillonnés à 5 Hz par Mind : vue, toucher, ouïe, pieds → Beliefs + carte.
##
## PRINCIPE NON NÉGOCIABLE : la perception ne lit jamais l'identité vraie d'un objet (sa sorte,
## ses propriétés cachées, son état interne) ni le plan du monde (WorldLayout). Elle n'utilise que :
## - l'apparence (`look`), bruitée selon la distance et l'obscurité ;
## - la position de l'objet, bruitée selon la distance, et sa géométrie visible (rayon, hauteur
##   du dessus) pour viser les rayons d'occultation et sentir le contact ;
## - la visibilité calculée (champ de vision, portée selon la lumière, rayons d'occultation) ;
## - les sons émis (Events.world_sound, Events.splash) et ce que le corps ressent
##   (proprioception, signaux bumped / blocked / fell_in_water / jump_finished) ;
## - le sol vu : hauteur, classe de couleur (world.ground_at) et profondeur d'eau aux points
##   réellement visibles.
## Simplification assumée : l'identité d'instance est donnée par la clé de l'entité (suivi
## d'objet parfait) ; tout le reste (position, apparence, concept) est estimé et bruité.
##
## Vision : champ de 140° autour de la direction de la tête, portée 14 m le jour, 6 m la nuit,
## 12 m pour ce qui luit ; occultation par rayons (masque 1) de l'œil vers le centre puis le haut
## de l'objet, ≤ 24 rayons par tick en tourniquet (priorité aux objets proches et saillants,
## résultat gardé CACHE_TTL s). Toucher : < 0,7 m, même hors champ (confiance faible).
## Sol : GROUND_RAYS directions × 4 distances par tick dans un cône devant la tête.

const FOV_DEG := 140.0
const RANGE_DAY := 14.0
const RANGE_NIGHT := 6.0
const RANGE_GLOW := 12.0
const GLOW_MIN := 0.05
const CANDIDATE_RADIUS := 16.0
const EYE_HEIGHT := 0.4
const TOUCH_DIST := 0.7
const TOUCH_CONF := 0.3
const MAX_RAYS := 24                ## rayons d'occultation par tick (objets + lieux attendus)
const SPOT_RESERVE := 2             ## rayons gardés pour vérifier les objets attendus
const MAX_SPOT_CHECKS := 4
const MISSING_SCAN := 64            ## instances examinées par tick pour « missing »
const CACHE_TTL := 1.2              ## s : validité d'un résultat d'occultation
const CLEAR_CONF := 0.5             ## confiance minimale d'une observation nette
const HEARING := 15.0               ## m de portée par unité de volume
const SIGHTING_GAP := 1.5           ## s sans percept = fin d'un épisode de vue
const MOVED_COOLDOWN := 2.0         ## s entre deux « moved » d'une même instance
const GROUND_RAYS := 4
const GROUND_DISTS := [1.5, 3.5, 6.5, 10.5]
const GROUND_HALF_ANGLE := 0.96     ## rad (≈ 55°) de part et d'autre de la tête
const SEED := 4207
const MAX_QUEUE := 64

var world                            ## World (non typé : développé en parallèle)
var creature                         ## Creature (non typé)
var beliefs: Beliefs
var rng := RandomNumberGenerator.new()
## Percepts du dernier tick : {key, pos, features: PackedFloat32Array(14), dist, bearing (rad,
## positif à droite), conf, seen, touched, fresh, pos_sd, feat_sd}.
var percepts: Array = []
var stats := {}

var _t := 0.0
var _vis_t := {}                     ## clé -> instant de la dernière vérification d'occultation
var _vis_v := {}                     ## clé -> résultat (visible ?)
var _app := {}                       ## clé -> apparence non bruitée (relue à chaque vérification)
var _feat := {}                      ## clé -> dernières caractéristiques bruitées
var _seen_t := {}                    ## clé -> instant du dernier percept
var _moved_t := {}                   ## clé -> instant du dernier « moved »
var _sighting := {}                  ## clé -> vrai si reconnue pendant l'épisode de vue courant
var _miss := {}                      ## clé -> vérifications « lieu vide » consécutives
var _miss_queue: Array = []
var _queue: Array = []               ## sons et signaux du corps reçus entre deux ticks
var _rays_left := 0
var _obj_rays := 0
var _ground_rays := 0
var _ground_phase := 0.0
var _last_pos := Vector3.INF
var _last_cell := -1
var _last_pose := ""
var _move_dir := Vector3.ZERO
var _nominal := {}                   ## allure -> vitesse de référence apprise
var _links: Array = []


func _init() -> void:
	reset_stats()


## Se connecte à Events.world_sound, Events.splash et aux signaux du corps qui existent.
func setup(p_world, p_creature, p_beliefs: Beliefs) -> void:
	teardown()
	world = p_world
	creature = p_creature
	beliefs = p_beliefs
	rng.seed = SEED
	var events := _autoload("Events")
	_link(events, "world_sound", _on_world_sound)
	_link(events, "splash", _on_splash)
	if creature != null:
		for s in ["bumped", "blocked", "fell_in_water", "jump_finished"]:
			if creature.has_signal(s):
				_link(creature, s, _on_body.bind(s))


func teardown() -> void:
	for l in _links:
		var o: Object = l[0]
		if is_instance_valid(o) and o.is_connected(l[1], l[2]):
			o.disconnect(l[1], l[2])
	_links.clear()


func _link(o: Object, sig: String, c: Callable) -> void:
	if o == null or not o.has_signal(sig):
		return
	if not o.is_connected(sig, c):
		o.connect(sig, c)
	_links.append([o, sig, c])


func reset_stats() -> void:
	stats = {"ticks": 0, "total_us": 0, "last_us": 0, "max_us": 0, "obj_rays": 0, "max_obj_rays": 0,
		"ground_rays": 0, "candidates": 0, "percepts": 0}


## Temps moyen d'un tick (ms) depuis le dernier reset_stats().
func mean_tick_ms() -> float:
	return float(stats["total_us"]) / maxf(float(stats["ticks"]), 1.0) / 1000.0


# --- Tick (5 Hz) ----------------------------------------------------------------------------------

func tick(dt: float) -> void:
	if world == null or beliefs == null or creature == null or not is_instance_valid(creature):
		return
	var t0 := Time.get_ticks_usec()
	_t += dt
	_rays_left = MAX_RAYS
	_obj_rays = 0
	_ground_rays = 0
	var pp := _proprio()
	var pos: Vector3 = pp["pos"]
	var eye := pos + Vector3(0.0, EYE_HEIGHT, 0.0)
	var fwd := _head_dir()
	var night := _night()
	var base_range := lerpf(RANGE_DAY, RANGE_NIGHT, night)
	beliefs.self_pos = pos
	var perceived := _see(pos, eye, fwd, night, base_range, str(pp.get("holding", "")))
	_sense_ground(pos, eye, fwd, base_range, pp, dt)
	_flush_queue(pos, fwd, perceived)
	var us := Time.get_ticks_usec() - t0
	stats["ticks"] += 1
	stats["total_us"] += us
	stats["last_us"] = us
	stats["max_us"] = maxi(int(stats["max_us"]), us)
	stats["obj_rays"] = _obj_rays
	stats["max_obj_rays"] = maxi(int(stats["max_obj_rays"]), _obj_rays)
	stats["ground_rays"] = _ground_rays
	stats["percepts"] = percepts.size()


func _proprio() -> Dictionary:
	var pp: Dictionary = {}
	if creature.has_method("get_proprio"):
		pp = creature.get_proprio()
	if not pp.has("pos"):
		pp["pos"] = creature.global_position
	return pp


## Direction horizontale de la tête (méthode du corps si elle existe, sinon −basis.z).
func _head_dir() -> Vector3:
	var d := Vector3.ZERO
	if creature.has_method("head_direction"):
		d = creature.head_direction()
	elif creature.has_method("get_head_direction"):
		d = creature.get_head_direction()
	else:
		d = -(creature.global_basis.z as Vector3)
	d.y = 0.0
	if d.length_squared() < 1e-8:
		return Vector3(0.0, 0.0, -1.0)
	return d.normalized()


func _night() -> float:
	if world.has_method("night"):
		return clampf(float(world.night()), 0.0, 1.0)
	var clock := _autoload("SimClock")
	return 1.0 - float(clock.call("daylight")) if clock else 0.0


## Autoload par son nom, résolu à l'exécution (les scripts lancés par -s sont compilés avant
## l'enregistrement des autoloads).
static func _autoload(name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(name) if tree and tree.root else null


# --- Vue et toucher ---------------------------------------------------------------------------------

func _see(pos: Vector3, eye: Vector3, fwd: Vector3, night: float, base_range: float, holding: String) -> Dictionary:
	percepts = []
	var perceived := {}
	var cands: Array = world.entities_near(pos, CANDIDATE_RADIUS)
	stats["candidates"] = cands.size()
	var half_fov := deg_to_rad(FOV_DEG * 0.5)
	var cos_half := cos(half_fov)
	var fx := fwd.x
	var fz := fwd.z
	var by_key := {}
	# Candidats dans le champ et à portée : tableaux parallèles (plus rapide que des dictionnaires).
	var v_ent: Array = []
	var v_info := PackedFloat32Array()      # 6 valeurs par candidat : d, ang, reach, glow, tol, touch
	var v_pts := PackedVector3Array()       # 3 points : position, centre, haut
	var codes := PackedFloat64Array()
	var touch_only: Array = []
	for e in cands:
		var key: String = e.key
		var p: Vector3 = e.position()
		by_key[key] = p
		var look: Dictionary = e.look
		var glow := float(look.get("glow", 0.0))
		var rad: float = e.radius
		var top_h: float = e.top_height if e.top_height > 0.0 else rad
		var center := p + Vector3(0.0, maxf(top_h * 0.5, 0.05), 0.0)
		var dx := p.x - pos.x
		var dz := p.z - pos.z
		var hd := sqrt(dx * dx + dz * dz)
		var d := eye.distance_to(center)
		var touch := hd - rad < TOUCH_DIST and absf(p.y - pos.y) < 1.2
		var reach := maxf(base_range, RANGE_GLOW) if glow > GLOW_MIN else base_range
		var ang := 0.0
		var in_fov := true
		if hd > 0.3:
			var c := (dx * fx + dz * fz) / hd
			in_fov = c >= cos_half
			ang = acos(clampf(c, -1.0, 1.0))
		if in_fov and d <= reach:
			var idx := v_ent.size()
			v_ent.append(e)
			v_info.append_array([d, ang, reach, glow, rad + 0.2, 1.0 if touch else 0.0])
			v_pts.append(p)
			v_pts.append(center)
			v_pts.append(p + Vector3(0.0, maxf(top_h * 0.95, 0.1), 0.0))
			var age := minf(_t - float(_vis_t.get(key, -100.0)), 10.0)
			var importance := 2.0 / (1.0 + d) + 0.6 * clampf(float(look.get("size", 0.0)) * 0.5, 0.0, 1.0) + glow
			var prio := (age + 0.15) * importance
			codes.append((1.0e6 - floorf(prio * 1.0e4)) * 1024.0 + float(idx))
		elif touch:
			touch_only.append([e, p, d, glow, rad])
	# Vérification d'occultation dans l'ordre de priorité (tri natif des codes).
	codes.sort()
	for code in codes:
		var idx := int(fposmod(code, 1024.0))
		var e = v_ent[idx]
		var key: String = e.key
		var b := idx * 6
		var touch := v_info[b + 5] > 0.5
		var vis := false
		var fresh := false
		if _rays_left >= 2 + SPOT_RESERVE:
			vis = _line_of_sight(e, eye, v_pts[idx * 3 + 1], v_pts[idx * 3 + 2], v_info[b + 4])
			_vis_t[key] = _t
			_vis_v[key] = vis
			_app[key] = Features.appearance(e.look)
			fresh = true
		elif _vis_t.has(key) and _t - float(_vis_t[key]) <= CACHE_TTL:
			vis = _vis_v[key]
		elif not touch:
			continue
		if vis:
			_percept(e, key, v_pts[idx * 3], pos, fwd, v_info[b], v_info[b + 1], v_info[b + 2], v_info[b + 3],
					night, half_fov, true, touch, fresh)
		elif touch:
			_percept(e, key, v_pts[idx * 3], pos, fwd, v_info[b], 0.0, 1.0, v_info[b + 3], night, half_fov,
					false, true, true)
	for t in touch_only:
		_percept(t[0], t[0].key, t[1], pos, fwd, t[2], 0.0, 1.0, t[3], night, half_fov, false, true, true)
	# Croyances et événements.
	for pc in percepts:
		_integrate(pc, pos, holding, perceived)
	_check_missing(pos, eye, Vector2(fx, fz), base_range, by_key, perceived)
	beliefs.end_observations(perceived)
	for key in _sighting.keys():
		if _t - float(_seen_t.get(key, -100.0)) > SIGHTING_GAP:
			_sighting.erase(key)
	return perceived


## Rayons de l'œil vers le centre puis vers le haut de l'objet (masque 1 : décor et sol).
## Le rayon qui touche l'objet lui-même, ou s'arrête tout près du point visé, compte comme vu.
func _line_of_sight(e, eye: Vector3, center: Vector3, top: Vector3, tol: float) -> bool:
	for target in [center, top]:
		var hit: Dictionary = world.raycast(eye, target, 1)
		_rays_left -= 1
		_obj_rays += 1
		if hit.is_empty():
			return true
		if _is_entity_collider(hit.get("collider"), e):
			return true
		if (hit["position"] as Vector3).distance_to(target) <= tol:
			return true
	return false


func _is_entity_collider(col: Variant, e) -> bool:
	if col == null or not is_instance_valid(col):
		return false
	if col == e.node:
		return true
	var n := col as Node
	var guard := 0
	while n != null and guard < 4:
		if n.has_meta("entity_key"):
			return str(n.get_meta("entity_key")) == e.key
		n = n.get_parent()
		guard += 1
	return false


## Fabrique un percept (bruit de position ∝ distance ; bruit d'apparence ∝ distance et obscurité).
func _percept(e, key: String, p: Vector3, pos: Vector3, fwd: Vector3, d: float, ang: float, reach: float,
		glow: float, night: float, half_fov: float, seen: bool, touch: bool, fresh: bool) -> void:
	var dark := night * (1.0 - clampf(glow * 4.0, 0.0, 1.0))
	var pos_sd := (0.02 + 0.015 * d) if seen else 0.05
	var noisy := Vector3(p.x + rng.randfn(0.0, pos_sd), p.y + rng.randfn(0.0, pos_sd * 0.3), p.z + rng.randfn(0.0, pos_sd))
	var feat_sd := (0.01 + 0.005 * d + 0.12 * dark) if seen else 0.2
	var feats: PackedFloat32Array
	if fresh:
		var app: PackedFloat32Array = _app.get(key, PackedFloat32Array())
		if app.is_empty():
			app = Features.appearance(e.look)
			_app[key] = app
		feats = PackedFloat32Array()
		feats.resize(app.size())
		for i in app.size():
			feats[i] = clampf(app[i] + rng.randfn(0.0, feat_sd), 0.0, 1.0)
		_feat[key] = feats
	else:
		feats = _feat.get(key, PackedFloat32Array())
	var conf := TOUCH_CONF
	if seen:
		var range_k := clampf(1.0 - d / maxf(reach, 0.01), 0.0, 1.0)
		var periph := clampf(ang / half_fov, 0.0, 1.0)
		conf = sqrt(range_k) * (1.0 - 0.35 * periph) * (1.0 - 0.4 * dark)
		if touch:
			conf = maxf(conf, TOUCH_CONF)
	var rel := Vector2(noisy.x - pos.x, noisy.z - pos.z)
	percepts.append({"key": key, "pos": noisy, "features": feats, "dist": rel.length(),
		"bearing": Vector2(fwd.x, fwd.z).angle_to(rel) if rel.length_squared() > 1e-8 else 0.0,
		"conf": conf, "seen": seen, "touched": touch, "fresh": fresh, "pos_sd": pos_sd, "feat_sd": feat_sd})


## Intègre un percept aux croyances : nouveauté, déplacement, changement, reconnaissance.
func _integrate(pc: Dictionary, pos: Vector3, holding: String, perceived: Dictionary) -> void:
	var key: String = pc["key"]
	perceived[key] = true
	var fresh: bool = pc["fresh"]
	var seen: bool = pc["seen"]
	var clear: bool = seen and fresh and float(pc["conf"]) >= CLEAR_CONF
	var feats: PackedFloat32Array = pc["features"] if fresh else PackedFloat32Array()
	var prev_t := float(_seen_t.get(key, -100.0))
	var r := beliefs.observe(key, pc["pos"], pc["pos_sd"], feats, pc["feat_sd"], pc["conf"], clear,
			pc["dist"], key == holding and holding != "")
	_seen_t[key] = _t
	_miss.erase(key)
	var inst: Dictionary = r["instance"]
	var recog := {}
	if clear and (not _sighting.has(key) or r["changed"]):
		_sighting[key] = true
		recog = _recognize(key, inst)
	var ipos: Vector3 = inst["pos"]
	if r["new"]:
		beliefs.add_event("new_thing", key, ipos, (0.4 + 0.5 * float(inst["novelty"])) if seen else 0.45,
				{"seen": seen, "touched": pc["touched"], "dist": pc["dist"], "concept_id": inst["concept_id"],
				"new_concept": bool(recog.get("created", false))})
	if r["changed"]:
		beliefs.add_event("changed", key, ipos, 0.6, {"concept_id": inst["concept_id"],
				"new_concept": bool(recog.get("created", false))})
	var moved := float(r["moved"])
	if moved > 0.0 and _t - float(_moved_t.get(key, -100.0)) >= MOVED_COOLDOWN:
		_moved_t[key] = _t
		var from: Vector3 = r["from"]
		beliefs.add_event("moved", key, ipos, 0.5, {"from": from, "dist": moved, "seen_again": r["was_gone"]})
		# Fuite : déplacement rapide qui l'éloigne de Lumi, alors que Lumi était tout près.
		var speed := moved / maxf(_t - prev_t, 0.2)
		var d_before := Vector2(from.x - pos.x, from.z - pos.z).length()
		var d_after := Vector2(ipos.x - pos.x, ipos.z - pos.z).length()
		if speed > 1.0 and d_before < 3.0 and d_after > d_before + 0.3 and _t - prev_t < 1.0:
			beliefs.add_event("fled", key, ipos, 0.6, {"from": from, "speed": speed})


func _recognize(key: String, inst: Dictionary) -> Dictionary:
	var c: ConceptLearner = beliefs.concepts
	if c == null:
		return {}
	var r := c.observe(inst["features"])
	beliefs.set_concept(key, int(r.get("concept_id", -1)), float(r.get("confidence", 0.0)), bool(r.get("created", false)))
	return r


## « missing » : un objet attendu dans le champ (lieu visible, ≤ 75 % de la portée) n'y est plus,
## constaté deux fois. On ne vérifie que des lieux réellement visibles (rayon vers le lieu).
func _check_missing(pos: Vector3, eye: Vector3, fwd2: Vector2, base_range: float, by_key: Dictionary, perceived: Dictionary) -> void:
	if _miss_queue.is_empty():
		_miss_queue = beliefs.instances.keys()
	var lim := base_range * 0.75
	var cos_m := cos(deg_to_rad(FOV_DEG * 0.5 * 0.85))
	var spots := 0
	var n := mini(MISSING_SCAN, _miss_queue.size())
	for k in n:
		var key: String = _miss_queue.pop_back()
		var inst: Dictionary = beliefs.instances.get(key, {})
		if inst.is_empty() or inst["gone"] or perceived.has(key):
			_miss.erase(key)
			continue
		if _t - float(_seen_t.get(key, -100.0)) < 1.0:
			continue
		var bp: Vector3 = inst["pos"]
		var dx := bp.x - pos.x
		var dz := bp.z - pos.z
		var hd := sqrt(dx * dx + dz * dz)
		if hd < 0.6 or hd > lim or dx * fwd2.x + dz * fwd2.y < cos_m * hd:
			continue
		if by_key.has(key) and Vector2((by_key[key] as Vector3).x - bp.x, (by_key[key] as Vector3).z - bp.z).length() < 1.0:
			_miss.erase(key)      # il est bien là (simplement pas encore revu)
			continue
		if spots >= MAX_SPOT_CHECKS or _rays_left < 1:
			_miss_queue.append(key)
			break
		var target := bp + Vector3(0.0, 0.15, 0.0)
		var hit: Dictionary = world.raycast(eye, target, 1)
		_rays_left -= 1
		_obj_rays += 1
		spots += 1
		if not hit.is_empty() and (hit["position"] as Vector3).distance_to(target) > 0.5:
			continue              # le lieu est caché : on ne peut pas conclure
		var m := int(_miss.get(key, 0)) + 1
		if m >= 2:
			_miss.erase(key)
			beliefs.mark_gone(key)
			beliefs.add_event("missing", key, bp, 0.5, {"expected": bp, "last_seen": inst["last_seen"]})
		else:
			_miss[key] = m


# --- Sol et pieds ---------------------------------------------------------------------------------

func _sense_ground(pos: Vector3, eye: Vector3, fwd: Vector3, base_range: float, pp: Dictionary, dt: float) -> void:
	var map: CognitiveMap = beliefs.map
	if map == null:
		return
	# Sous les pieds : classe de sol sentie, profondeur d'eau ressentie.
	var g := int(pp.get("ground", -1))
	if g < 0:
		g = int(world.ground_at(pos.x, pos.z))
	var wd := float(pp["water_depth"]) if pp.has("water_depth") else float(world.water_depth_at(pos.x, pos.z))
	map.observe_cell(pos.x, pos.z, g, float(world.height_at(pos.x, pos.z)), wd)
	map.visit(pos)
	var cell := CognitiveMap.index_of(pos.x, pos.z)
	if cell != _last_cell:
		_last_cell = cell
		var cx := floorf(pos.x) + 0.5
		var cz := floorf(pos.z) + 0.5
		for oz in [-1.0, 0.0, 1.0]:
			for ox in [-1.0, 0.0, 1.0]:
				if ox != 0.0 or oz != 0.0:
					_observe_ground(map, cx + ox, cz + oz)
	# Vitesse réellement obtenue sur ce sol → coût appris.
	var pose := str(pp.get("pose", ""))
	if _last_pos != Vector3.INF and dt > 0.0:
		var disp := Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length()
		if disp > 0.02:
			_move_dir = Vector3(pos.x - _last_pos.x, 0.0, pos.z - _last_pos.z).normalized()
		var steady := (pose == "walk" or pose == "run") and pose == _last_pose
		if steady and bool(pp.get("on_floor", true)) and not bool(pp.get("stuck", false)):
			var speed := disp / dt
			var want := _intended_speed(pp)
			if want <= 0.0:
				want = _nominal_speed(pose, speed)
			if want > 0.05:
				map.record_traversal(g, speed / want)
	_last_pos = pos
	_last_pose = pose
	# Sol vu : quelques directions × 4 distances, décalées à chaque tick pour couvrir le cône.
	var fwd2 := Vector2(fwd.x, fwd.z)
	var scale := clampf(base_range / RANGE_DAY, 0.3, 1.0)
	_ground_phase = fposmod(_ground_phase + 0.381966, 1.0)
	var step := 2.0 * GROUND_HALF_ANGLE / float(GROUND_RAYS)
	for k in GROUND_RAYS:
		var u := fposmod(_ground_phase + float(k) * 0.618034, 1.0)
		var dir := fwd2.rotated(-GROUND_HALF_ANGLE + (float(k) + u) * step)
		for j in GROUND_DISTS.size():
			var v := fposmod(_ground_phase * 1.7 + float(j) * 0.37 + float(k) * 0.21, 1.0)
			var r: float = float(GROUND_DISTS[j]) * scale * (0.85 + 0.3 * v)
			var x := pos.x + dir.x * r
			var z := pos.z + dir.y * r
			if not CognitiveMap.inside(x, z):
				break
			var gy := float(world.height_at(x, z))
			var target := Vector3(x, gy + 0.05, z)
			var hit: Dictionary = world.raycast(eye, target, 1)
			_ground_rays += 1
			if hit.is_empty():
				map.observe_cell(x, z, int(world.ground_at(x, z)), gy, float(world.water_depth_at(x, z)))
				continue
			var hp: Vector3 = hit["position"]
			var col: Variant = hit.get("collider")
			var gh := float(world.height_at(hp.x, hp.z))
			var above := hp.y - gh
			var nrm: Vector3 = hit.get("normal", Vector3.UP)
			var ground_hit := _is_ground(col)
			if ground_hit:
				_observe_ground(map, hp.x, hp.z)
			elif nrm.y > 0.7 and above <= CognitiveMap.STEP_MAX:
				# Dessus bas et plat d'un objet (plancher…) : on y marche à sa hauteur.
				map.observe_cell(hp.x, hp.z, int(world.ground_at(hp.x, hp.z)), hp.y, float(world.water_depth_at(hp.x, hp.z)))
			else:
				# Flanc d'un objet (même touché près de sa base) : obstacle d'au moins une marche.
				map.observe_obstacle(hp.x, hp.z, gh, maxf(above, CognitiveMap.STEP_MAX + 0.05))
			if not ground_hit or hp.distance_to(target) > 1.0:
				break           # la suite de cette direction est cachée


func _observe_ground(map: CognitiveMap, x: float, z: float) -> void:
	if CognitiveMap.inside(x, z):
		map.observe_cell(x, z, int(world.ground_at(x, z)), float(world.height_at(x, z)), float(world.water_depth_at(x, z)))


func _is_ground(col: Variant) -> bool:
	return col != null and is_instance_valid(col) and (col as Object).has_meta("ground")


func _intended_speed(pp: Dictionary) -> float:
	for k in ["target_speed", "intended_speed", "wish_speed", "desired_speed"]:
		if pp.has(k):
			return float(pp[k])
	return -1.0


## Vitesse de référence d'une allure, apprise (suit vite les hausses, oublie lentement) :
## le rapport vitesse obtenue / référence mesure ce que le sol coûte.
func _nominal_speed(pose: String, speed: float) -> float:
	var n := float(_nominal.get(pose, 0.0))
	if n <= 0.0:
		n = speed
	elif speed > n:
		n = lerpf(n, speed, 0.3)
	else:
		n = lerpf(n, speed, 0.004)
	_nominal[pose] = n
	return n


# --- Ouïe et corps ----------------------------------------------------------------------------------

func _on_world_sound(position: Vector3, loudness: float, timbre: String) -> void:
	_enqueue({"type": "sound", "pos": position, "loudness": loudness, "timbre": timbre})


func _on_splash(position: Vector3, strength: float) -> void:
	_enqueue({"type": "splash", "pos": position, "loudness": strength, "timbre": "plouf"})


func _on_body(...args: Array) -> void:
	var name := str(args.pop_back())
	_enqueue({"type": name, "args": args})


func _enqueue(ev: Dictionary) -> void:
	_queue.append(ev)
	while _queue.size() > MAX_QUEUE:
		_queue.pop_front()


func _flush_queue(pos: Vector3, fwd: Vector3, perceived: Dictionary) -> void:
	var queue := _queue
	_queue = []
	for ev in queue:
		var type: String = ev["type"]
		var a: Array = ev.get("args", [])
		match type:
			"sound", "splash":
				_hear(ev, pos, fwd, perceived)
			"bumped":
				var key := str(a[0]) if a.size() > 0 else ""
				var imp := float(a[1]) if a.size() > 1 else 0.0
				beliefs.add_event("bumped", key, pos, 0.3 + 0.5 * clampf(imp, 0.0, 1.0), {"impulse": imp})
			"blocked":
				var at: Vector3 = a[0] if a.size() > 0 and a[0] is Vector3 else pos
				var reason := str(a[1]) if a.size() > 1 else ""
				var ahead := _move_dir if _move_dir.length_squared() > 0.01 else fwd
				var op := at + ahead * 0.6
				if beliefs.map:
					beliefs.map.mark_blocked(op, reason)
				beliefs.add_event("blocked", "", op, 0.45, {"reason": reason, "at": at})
			"fell_in_water":
				beliefs.add_event("fell_in_water", "", pos, 0.9, {})
			"jump_finished":
				var res: Dictionary = a[0] if a.size() > 0 and a[0] is Dictionary else {}
				var landed := str(res.get("landed_on", ""))
				var key := "" if landed in ["", "ground", "water"] else landed
				var endp: Variant = res.get("end", pos)
				beliefs.add_event("jump_finished", key, endp if endp is Vector3 else pos,
						0.5 if bool(res.get("fell", false)) else 0.35, res.duplicate(true))


## Son entendu si la distance ≤ volume × 15 m : direction (bruitée), distance estimée, source
## si un objet perçu se trouve là. Les petits bruits sous Lumi (ses pas) sont ignorés.
func _hear(ev: Dictionary, pos: Vector3, fwd: Vector3, perceived: Dictionary) -> void:
	var sp: Vector3 = ev["pos"]
	var loud := maxf(float(ev["loudness"]), 0.0)
	var rel := Vector3(sp.x - pos.x, 0.0, sp.z - pos.z)
	var d := rel.length()
	var reach := loud * HEARING
	if ev["type"] == "splash":
		reach = maxf(reach, 6.0)
	if d > reach:
		return
	if ev["type"] == "sound" and d < 0.6 and loud < 0.4:
		return
	var dir := rel / d if d > 1e-3 else fwd
	dir = dir.rotated(Vector3.UP, rng.randfn(0.0, 0.12))
	var d_est := maxf(d * (1.0 + rng.randfn(0.0, 0.2)), 0.0)
	var heard := loud * (1.0 - d / maxf(reach, 0.01))
	var src := ""
	var best := 1.2
	for key in perceived:
		var ip: Vector3 = beliefs.instance(key).get("pos", Vector3.INF)
		var dd := ip.distance_to(sp)
		if dd < best:
			best = dd
			src = key
	var epos: Vector3 = beliefs.instance(src)["pos"] if src != "" else pos + dir * d_est
	var data := {"dir": dir, "bearing": Vector2(fwd.x, fwd.z).angle_to(Vector2(dir.x, dir.z)),
		"dist": d_est, "loudness": heard, "seen": src != "", "timbre": str(ev.get("timbre", ""))}
	var sal := 0.15 + 0.8 * heard + (0.2 if ev["type"] == "splash" else 0.0)
	beliefs.add_event(ev["type"], src, epos, sal, data)
