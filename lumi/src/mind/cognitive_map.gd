class_name CognitiveMap
extends RefCounted
## Carte cognitive APPRISE par Lumi : grille de 1 m (128 × 128) couvrant x, z ∈ [−64, 64].
##
## Rien n'y vient du plan du monde : chaque cellule est remplie par la perception (sol vu,
## hauteur, profondeur d'eau, obstacles vus) et par le corps (blocages, vitesse obtenue sous
## les pieds). Planification par AStarGrid2D (diagonales sans couper les coins), mis à jour
## cellule par cellule :
## - cellule inconnue = praticable, coût optimiste UNKNOWN_WEIGHT (1,2) ;
## - eau profonde (> 0,32 m), pente forte, obstacle vu ou blocage heurté = solide ;
## - poids d'une cellule connue = 1 / vitesse apprise de sa classe de sol (1 au départ).
## Stockage compact (tableaux « Packed ») ; sérialisation base64 compressée (Marshalls).

const FORMAT := "lumi.cogmap"
const VERSION := 1
const N := 128
const HALF := 64.0
const CELLS := N * N
const UNKNOWN_CLASS := 255
const MAX_CLASSES := 16
const UNKNOWN_WEIGHT := 1.2
const DEEP_WATER := 0.32          ## m : au-delà, l'eau est infranchissable à pied
const SLOPE_MAX := 0.75           ## m de dénivelé entre deux cellules voisines (≈ 37°)
const STEP_MAX := 0.22            ## m : un obstacle vu plus haut barre le passage
const MIN_SPEED := 0.08
const MAX_WEIGHT := 12.0
const BUMP_TTL := 900.0           ## s (temps du monde) : un blocage heurté finit par être oublié
const AVG_MAX := 8                ## moyenne glissante des hauteurs sur 8 observations au plus
const FREE_GAIN := 0.08           ## preuve « sol libre vu » (lente)
const OBSTACLE_KEEP := 0.25       ## preuve « obstacle vu » (forte)
const SPEED_ALPHA_MIN := 0.05
const CLUSTER_MAX := 16           ## cellules frontières au plus par groupe
const GAIN_RADIUS := 3            ## fenêtre de comptage de l'inconnu (gain d'information)

## Drapeaux par cellule (bits).
const F_KNOWN := 1
const F_DEEP := 2
const F_STEEP := 4
const F_SOLID := 8                ## solidité actuellement appliquée à l'A* (dérivée)
const F_FRONTIER := 16            ## cellule frontière (dérivée)
const SAVED_FLAGS := F_KNOWN | F_DEEP | F_STEEP

var flags := PackedByteArray()
var ground_class := PackedByteArray()      ## classe de sol vue (255 = inconnue)
var height := PackedFloat32Array()         ## hauteur estimée du sol (m)
var water := PackedFloat32Array()          ## profondeur d'eau estimée (m)
var passable := PackedFloat32Array()       ## probabilité de passage (preuves d'obstacle vu)
var obs_count := PackedByteArray()         ## observations (saturé à 255)
var visits := PackedInt32Array()
var last_visit := PackedFloat64Array()     ## temps du monde de la dernière visite (0 = jamais)
var bump_time := PackedFloat64Array()      ## dernier blocage heurté (0 = aucun)
var speeds := PackedFloat32Array()         ## vitesse apprise par classe de sol (vitesse obtenue / voulue)
var speed_n := PackedInt32Array()
var astar: AStarGrid2D
## Source de temps facultative (tests) ; sinon SimClock.world_time.
var time_source := Callable()

var _known_count := 0
var _frontier := {}                        ## index -> true
var _bumped := {}                          ## index -> true (blocages actifs)
var _bump_reason := {}                     ## index -> raison (non sauvegardée)
var _weight := PackedFloat32Array()        ## poids appliqué à l'A* (cache)
var _applied_speed := PackedFloat32Array()
var _weights_dirty := false
var _last_visit_cell := -1


func _init() -> void:
	_reset()


func _reset() -> void:
	flags = _bytes(0)
	ground_class = _bytes(UNKNOWN_CLASS)
	height = PackedFloat32Array()
	height.resize(CELLS)
	height.fill(0.0)
	water = height.duplicate()
	passable = PackedFloat32Array()
	passable.resize(CELLS)
	passable.fill(1.0)
	obs_count = _bytes(0)
	visits = PackedInt32Array()
	visits.resize(CELLS)
	visits.fill(0)
	last_visit = PackedFloat64Array()
	last_visit.resize(CELLS)
	last_visit.fill(0.0)
	bump_time = last_visit.duplicate()
	speeds = PackedFloat32Array()
	speeds.resize(MAX_CLASSES)
	speeds.fill(1.0)
	speed_n = PackedInt32Array()
	speed_n.resize(MAX_CLASSES)
	speed_n.fill(0)
	_applied_speed = speeds.duplicate()
	_weights_dirty = false
	_known_count = 0
	_frontier = {}
	_bumped = {}
	_bump_reason = {}
	_last_visit_cell = -1
	_setup_astar()


static func _bytes(v: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(CELLS)
	b.fill(v)
	return b


func _setup_astar() -> void:
	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, N, N)
	astar.cell_size = Vector2(1, 1)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	astar.update()
	astar.fill_weight_scale_region(astar.region, UNKNOWN_WEIGHT)
	_weight = PackedFloat32Array()
	_weight.resize(CELLS)
	_weight.fill(UNKNOWN_WEIGHT)


func _now() -> float:
	if time_source.is_valid():
		return float(time_source.call())
	var clock := _autoload("SimClock")
	return float(clock.get("world_time")) if clock else 0.0


## Autoload par son nom, résolu à l'exécution (les scripts lancés par -s sont compilés avant
## l'enregistrement des autoloads).
static func _autoload(name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(name) if tree and tree.root else null


# --- Repères ------------------------------------------------------------------------------------

static func cell_of(x: float, z: float) -> Vector2i:
	return Vector2i(clampi(floori(x + HALF), 0, N - 1), clampi(floori(z + HALF), 0, N - 1))


static func index_of(x: float, z: float) -> int:
	var c := cell_of(x, z)
	return c.y * N + c.x


static func inside(x: float, z: float) -> bool:
	return x > -HALF and x < HALF and z > -HALF and z < HALF


## Centre d'une cellule (hauteur estimée si connue, sinon 0).
func cell_center(c: Vector2i) -> Vector3:
	var i := c.y * N + c.x
	return Vector3(c.x - HALF + 0.5, height[i], c.y - HALF + 0.5)


func is_known(pos: Vector3) -> bool:
	return inside(pos.x, pos.z) and (flags[index_of(pos.x, pos.z)] & F_KNOWN) != 0


func is_solid(pos: Vector3) -> bool:
	return inside(pos.x, pos.z) and (flags[index_of(pos.x, pos.z)] & F_SOLID) != 0


func ground_class_at(pos: Vector3) -> int:
	if not inside(pos.x, pos.z):
		return -1
	var g := ground_class[index_of(pos.x, pos.z)]
	return -1 if g == UNKNOWN_CLASS else g


## Hauteur estimée du sol, ou `fallback` si la cellule est inconnue.
func estimated_height(x: float, z: float, fallback := 0.0) -> float:
	if not inside(x, z):
		return fallback
	var i := index_of(x, z)
	return height[i] if (flags[i] & F_KNOWN) != 0 else fallback


func known_fraction() -> float:
	return float(_known_count) / float(CELLS)


func known_count() -> int:
	return _known_count


func frontier_count() -> int:
	return _frontier.size()


# --- Observations ---------------------------------------------------------------------------------

## Sol vu (ou senti sous les pieds) en (x, z) : classe de couleur, hauteur, profondeur d'eau.
func observe_cell(x: float, z: float, p_ground_class: int, p_height: float, water_depth: float) -> void:
	if not inside(x, z):
		return
	var i := index_of(x, z)
	var f := flags[i]
	var n := obs_count[i]
	if (f & F_KNOWN) == 0 or n == 0:
		height[i] = p_height
		water[i] = maxf(water_depth, 0.0)
	else:
		var k := 1.0 / float(mini(n + 1, AVG_MAX))
		height[i] += (p_height - height[i]) * k
		water[i] += (maxf(water_depth, 0.0) - water[i]) * k
	obs_count[i] = mini(n + 1, 255)
	ground_class[i] = clampi(p_ground_class, 0, UNKNOWN_CLASS - 1)
	passable[i] += (1.0 - passable[i]) * FREE_GAIN
	_set_known(i)
	f = flags[i]
	f = (f | F_DEEP) if water[i] > DEEP_WATER else (f & ~F_DEEP)
	flags[i] = f
	_update_steep_around(i)
	_refresh(i)


## Obstacle vu (rayon arrêté par autre chose que le sol) : `obstacle_height` au-dessus du sol.
## Un obstacle plus bas que STEP_MAX ne barre pas le passage.
func observe_obstacle(x: float, z: float, ground_height: float, obstacle_height: float) -> void:
	if not inside(x, z) or obstacle_height <= STEP_MAX:
		return
	var i := index_of(x, z)
	if (flags[i] & F_KNOWN) == 0:
		height[i] = ground_height
	if i != _last_visit_cell:   # la cellule où se tient Lumi est praticable, quoi qu'on y voie
		passable[i] *= OBSTACLE_KEEP
	_set_known(i)
	_refresh(i)


## Blocage ressenti par le corps (mur, objet, pente, eau profonde, bord du monde) en `pos`.
func mark_blocked(pos: Vector3, reason: String) -> void:
	if not inside(pos.x, pos.z):
		return
	var i := index_of(pos.x, pos.z)
	if i == _last_visit_cell:
		return   # jamais la cellule où se tient Lumi : il s'y enfermerait
	bump_time[i] = maxf(_now(), 1.0)
	_bumped[i] = true
	_bump_reason[i] = reason
	_refresh(i)


## Raison du dernier blocage heurté dans la cellule de `pos` ("" si aucun).
func bump_reason(pos: Vector3) -> String:
	if not inside(pos.x, pos.z):
		return ""
	var i := index_of(pos.x, pos.z)
	return str(_bump_reason.get(i, "")) if bump_time[i] > 0.0 else ""


## Vitesse obtenue / vitesse voulue sur une classe de sol (moyenne glissante, a priori 1).
func record_traversal(p_ground_class: int, speed_ratio: float) -> void:
	if p_ground_class < 0 or p_ground_class >= MAX_CLASSES:
		return
	var r := clampf(speed_ratio, 0.0, 2.0)
	var n := speed_n[p_ground_class]
	var a := maxf(1.0 / float(n + 2), SPEED_ALPHA_MIN)
	speeds[p_ground_class] = lerpf(speeds[p_ground_class], r, a)
	speed_n[p_ground_class] = n + 1
	var old := _applied_speed[p_ground_class]
	if absf(speeds[p_ground_class] - old) > 0.03 * maxf(old, 0.1):
		_weights_dirty = true


func learned_speed(p_ground_class: int) -> float:
	if p_ground_class < 0 or p_ground_class >= MAX_CLASSES:
		return 1.0
	return speeds[p_ground_class]


## Lumi se trouve en `pos` : compte une visite par entrée dans une cellule. Il s'y tient : un
## blocage heurté y est effacé et un obstacle vu affaibli (une nouvelle preuve le rétablira).
func visit(pos: Vector3) -> void:
	if not inside(pos.x, pos.z):
		return
	var i := index_of(pos.x, pos.z)
	if i != _last_visit_cell:
		visits[i] = mini(visits[i] + 1, 0x7FFFFFFF)
		_last_visit_cell = i
	last_visit[i] = _now()
	if bump_time[i] > 0.0 or passable[i] < 0.5:
		bump_time[i] = 0.0
		_bumped.erase(i)
		_bump_reason.erase(i)
		passable[i] = maxf(passable[i], 0.6)
		_refresh(i)


func visits_at(pos: Vector3) -> int:
	return visits[index_of(pos.x, pos.z)] if inside(pos.x, pos.z) else 0


func last_visit_at(pos: Vector3) -> float:
	return last_visit[index_of(pos.x, pos.z)] if inside(pos.x, pos.z) else 0.0


# --- Mise à jour incrémentale ---------------------------------------------------------------------

func _set_known(i: int) -> void:
	if (flags[i] & F_KNOWN) != 0:
		return
	flags[i] = flags[i] | F_KNOWN
	_known_count += 1
	# La cellule et ses voisines peuvent gagner ou perdre leur statut de frontière.
	var x := i % N
	var z := i / N
	for dz in range(-1, 2):
		var nz := z + dz
		if nz < 0 or nz >= N:
			continue
		for dx in range(-1, 2):
			var nx := x + dx
			if nx >= 0 and nx < N:
				_update_frontier(nz * N + nx)


func _is_solid_idx(i: int) -> bool:
	if bump_time[i] > 0.0:
		return true
	if passable[i] < 0.5:
		return true
	var f := flags[i]
	if (f & F_KNOWN) == 0:
		return false
	return (f & (F_DEEP | F_STEEP)) != 0


func _cell_weight(i: int) -> float:
	if (flags[i] & F_KNOWN) == 0:
		return UNKNOWN_WEIGHT
	var c := ground_class[i]
	if c >= MAX_CLASSES:
		return 1.0
	return clampf(1.0 / maxf(speeds[c], MIN_SPEED), 0.1, MAX_WEIGHT)


## Applique à l'A* la solidité et le poids d'une cellule (seulement s'ils changent).
func _refresh(i: int) -> void:
	var c := Vector2i(i % N, i / N)
	var solid := _is_solid_idx(i)
	var f := flags[i]
	if solid != ((f & F_SOLID) != 0):
		astar.set_point_solid(c, solid)
		flags[i] = (f | F_SOLID) if solid else (f & ~F_SOLID)
		_update_frontier(i)
	var w := _cell_weight(i)
	if absf(w - _weight[i]) > 1e-4:
		_weight[i] = w
		astar.set_point_weight_scale(c, w)


func _eval_steep(i: int) -> bool:
	var x := i % N
	var z := i / N
	var h := height[i]
	var steep := false
	if x > 0 and (flags[i - 1] & F_KNOWN) != 0 and absf(height[i - 1] - h) > SLOPE_MAX:
		steep = true
	elif x < N - 1 and (flags[i + 1] & F_KNOWN) != 0 and absf(height[i + 1] - h) > SLOPE_MAX:
		steep = true
	elif z > 0 and (flags[i - N] & F_KNOWN) != 0 and absf(height[i - N] - h) > SLOPE_MAX:
		steep = true
	elif z < N - 1 and (flags[i + N] & F_KNOWN) != 0 and absf(height[i + N] - h) > SLOPE_MAX:
		steep = true
	var f := flags[i]
	var was := (f & F_STEEP) != 0
	if steep != was:
		flags[i] = (f | F_STEEP) if steep else (f & ~F_STEEP)
		return true
	return false


func _update_steep_around(i: int) -> void:
	_eval_steep(i)
	var x := i % N
	var z := i / N
	for j in [i - 1 if x > 0 else -1, i + 1 if x < N - 1 else -1, i - N if z > 0 else -1, i + N if z < N - 1 else -1]:
		if j >= 0 and (flags[j] & F_KNOWN) != 0 and _eval_steep(j):
			_refresh(j)


## Frontière = cellule connue, non solide, voisine (8-connexité) d'une cellule inconnue.
func _update_frontier(i: int) -> void:
	var f := flags[i]
	var is_f := false
	if (f & F_KNOWN) != 0 and (f & F_SOLID) == 0:
		var x := i % N
		var z := i / N
		for dz in range(-1, 2):
			var nz := z + dz
			if nz < 0 or nz >= N:
				continue
			for dx in range(-1, 2):
				var nx := x + dx
				if nx < 0 or nx >= N:
					continue
				if (flags[nz * N + nx] & F_KNOWN) == 0:
					is_f = true
					break
			if is_f:
				break
	if is_f != ((f & F_FRONTIER) != 0):
		if is_f:
			flags[i] = f | F_FRONTIER
			_frontier[i] = true
		else:
			flags[i] = f & ~F_FRONTIER
			_frontier.erase(i)


## Entretien paresseux : oubli des vieux blocages, poids des classes dont la vitesse a changé.
func _maintain() -> void:
	if not _bumped.is_empty():
		var now := _now()
		for i in _bumped.keys():
			if now - bump_time[i] > BUMP_TTL:
				bump_time[i] = 0.0
				_bumped.erase(i)
				_bump_reason.erase(i)
				_refresh(i)
	if _weights_dirty:
		_apply_class_weights()


func _apply_class_weights() -> void:
	for i in CELLS:
		if (flags[i] & F_KNOWN) == 0:
			continue
		var w := _cell_weight(i)
		if absf(w - _weight[i]) > 1e-4:
			_weight[i] = w
			astar.set_point_weight_scale(Vector2i(i % N, i / N), w)
	_applied_speed = speeds.duplicate()
	_weights_dirty = false


# --- Planification ----------------------------------------------------------------------------------

## Chemin de `from` à `to` sur la carte apprise : premier point = `from`, puis les points de
## virage (points alignés supprimés), dernier point = `to` (ou la cellule libre la plus proche
## si `to` est dans une cellule solide). Hauteurs = sol estimé. Vide si impossible.
func plan(from: Vector3, to: Vector3) -> PackedVector3Array:
	_maintain()
	var out := PackedVector3Array()
	var fc := cell_of(from.x, from.z)
	var tc := cell_of(to.x, to.z)
	var goal := tc
	var exact := true
	if astar.is_point_solid(tc):
		goal = _nearest_free(tc, 3, fc)
		if goal.x < 0:
			return out
		exact = false
	# Départ marqué solide : on part de la cellule libre la plus proche (le corps saura en sortir).
	var start := fc
	if astar.is_point_solid(fc):
		var nf := _nearest_free(fc, 3, tc)
		if nf.x >= 0:
			start = nf
	var from_solid := astar.is_point_solid(start)
	if from_solid:
		astar.set_point_solid(start, false)
	var ids: Array[Vector2i] = astar.get_id_path(start, goal)
	if from_solid:
		astar.set_point_solid(start, true)
	if ids.is_empty():
		return out
	out.append(Vector3(from.x, estimated_height(from.x, from.z, from.y), from.z))
	if start != fc:
		out.append(_point(start, out[0].y))
	var last_y := out[out.size() - 1].y
	for k in range(1, ids.size() - 1):
		if ids[k] - ids[k - 1] != ids[k + 1] - ids[k]:
			var p := _point(ids[k], last_y)
			last_y = p.y
			out.append(p)
	if exact:
		out.append(Vector3(to.x, estimated_height(to.x, to.z, to.y), to.z))
	else:
		out.append(_point(goal, last_y))
	return out


func _point(c: Vector2i, fallback_y: float) -> Vector3:
	var i := c.y * N + c.x
	var y := height[i] if (flags[i] & F_KNOWN) != 0 else fallback_y
	return Vector3(c.x - HALF + 0.5, y, c.y - HALF + 0.5)


## Cellule non solide la plus proche de `c` (rayon de Tchebychev ≤ r) ; (-1, -1) sinon.
func _nearest_free(c: Vector2i, r: int, toward: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := INF
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var q := c + Vector2i(dx, dz)
			if q.x < 0 or q.y < 0 or q.x >= N or q.y >= N or astar.is_point_solid(q):
				continue
			var d := Vector2(dx, dz).length() + 0.01 * Vector2(q - toward).length()
			if d < best_d:
				best_d = d
				best = q
	return best


## Longueur d'un chemin (m), utile pour comparer des plans.
static func path_length(points: PackedVector3Array) -> float:
	var total := 0.0
	for k in range(1, points.size()):
		total += Vector2(points[k].x - points[k - 1].x, points[k].z - points[k - 1].z).length()
	return total


# --- Frontières -------------------------------------------------------------------------------------

## Points d'exploration (Array[Vector3]) triés par gain d'information / distance.
func frontiers(from: Vector3, max_n := 8) -> Array:
	var out := []
	for c in frontier_clusters(from, max_n):
		out.append(c["pos"])
	return out


## Groupes de cellules frontières (≤ CLUSTER_MAX cellules, 8-connexité) :
## [{pos: Vector3, size, gain (cellules inconnues autour), dist, score}] triés par score.
func frontier_clusters(from: Vector3, max_n := 8) -> Array:
	_maintain()
	var keys := _frontier.keys()
	keys.sort()
	var visited := {}
	var groups := []
	for start in keys:
		if visited.has(start):
			continue
		visited[start] = true
		var queue := PackedInt32Array([start])
		var head := 0
		var sx := 0.0
		var sz := 0.0
		while head < queue.size() and head < CLUSTER_MAX:
			var j := queue[head]
			head += 1
			var x := j % N
			var z := j / N
			sx += x
			sz += z
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var nx := x + dx
					var nz := z + dz
					if nx < 0 or nz < 0 or nx >= N or nz >= N:
						continue
					var k := nz * N + nx
					if _frontier.has(k) and not visited.has(k) and queue.size() < CLUSTER_MAX:
						visited[k] = true
						queue.append(k)
		var cells := queue.slice(0, head)
		var cx := sx / float(head)
		var cz := sz / float(head)
		var best := cells[0]
		var bd := INF
		for j in cells:
			var d := Vector2(j % N - cx, j / N - cz).length_squared()
			if d < bd:
				bd = d
				best = j
		var p := Vector3(best % N - HALF + 0.5, height[best], best / N - HALF + 0.5)
		var dist := Vector2(p.x - from.x, p.z - from.z).length()
		if dist < 1.0:
			continue
		var gain := _unknown_around(best)
		groups.append({"pos": p, "size": head, "gain": gain, "dist": dist,
			"score": float(gain) / (dist + 2.0), "index": best})
	groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["score"] != b["score"]:
			return a["score"] > b["score"]
		return a["index"] < b["index"])
	if groups.size() > max_n:
		groups.resize(max_n)
	return groups


func _unknown_around(i: int) -> int:
	var x := i % N
	var z := i / N
	var n := 0
	for nz in range(maxi(z - GAIN_RADIUS, 0), mini(z + GAIN_RADIUS + 1, N)):
		for nx in range(maxi(x - GAIN_RADIUS, 0), mini(x + GAIN_RADIUS + 1, N)):
			if (flags[nz * N + nx] & F_KNOWN) == 0:
				n += 1
	return n


# --- Sérialisation ------------------------------------------------------------------------------------

static func _pack(b: PackedByteArray) -> String:
	# raw_to_base64 d'un tableau vide écrit « Condition ret.is_empty() » : "" (relu comme vide).
	var z := b.compress(FileAccess.COMPRESSION_DEFLATE) if not b.is_empty() else PackedByteArray()
	return "" if z.is_empty() else Marshalls.raw_to_base64(z)


static func _unpack(s: Variant, size: int) -> PackedByteArray:
	if not (s is String) or (s as String).is_empty():
		return PackedByteArray()
	var raw := Marshalls.base64_to_raw(s)
	if raw.is_empty():
		return PackedByteArray()
	var out := raw.decompress(size, FileAccess.COMPRESSION_DEFLATE)
	return out if out.size() == size else PackedByteArray()


func to_dict() -> Dictionary:
	var fl := flags.duplicate()
	for i in CELLS:
		fl[i] = fl[i] & SAVED_FLAGS
	return {"format": FORMAT, "version": VERSION, "n": N,
		"flags": _pack(fl), "cls": _pack(ground_class), "obs": _pack(obs_count),
		"h": _pack(height.to_byte_array()), "wd": _pack(water.to_byte_array()),
		"p": _pack(passable.to_byte_array()), "vis": _pack(visits.to_byte_array()),
		"last": _pack(last_visit.to_byte_array()), "bump": _pack(bump_time.to_byte_array()),
		"speed": Array(speeds), "speed_n": Array(speed_n)}


## Restaure une carte ; renvoie faux (carte vierge) si le format est invalide.
func from_dict(d: Dictionary) -> bool:
	_reset()
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION or int(d.get("n", 0)) != N:
		return false
	var fl := _unpack(d.get("flags"), CELLS)
	var cls := _unpack(d.get("cls"), CELLS)
	var obs := _unpack(d.get("obs"), CELLS)
	var h := _unpack(d.get("h"), CELLS * 4)
	var wd := _unpack(d.get("wd"), CELLS * 4)
	var p := _unpack(d.get("p"), CELLS * 4)
	var vis := _unpack(d.get("vis"), CELLS * 4)
	var last := _unpack(d.get("last"), CELLS * 8)
	var bump := _unpack(d.get("bump"), CELLS * 8)
	var sp: Array = d.get("speed", [])
	var spn: Array = d.get("speed_n", [])
	if fl.is_empty() or cls.is_empty() or obs.is_empty() or h.is_empty() or wd.is_empty() or p.is_empty() \
			or vis.is_empty() or last.is_empty() or bump.is_empty() or sp.size() != MAX_CLASSES or spn.size() != MAX_CLASSES:
		return false
	for i in CELLS:
		fl[i] = fl[i] & SAVED_FLAGS
	flags = fl
	ground_class = cls
	obs_count = obs
	height = h.to_float32_array()
	water = wd.to_float32_array()
	passable = p.to_float32_array()
	visits = vis.to_int32_array()
	last_visit = last.to_float64_array()
	bump_time = bump.to_float64_array()
	for c in MAX_CLASSES:
		speeds[c] = float(sp[c])
		speed_n[c] = int(spn[c])
	_applied_speed = speeds.duplicate()
	# Reconstruction des structures dérivées : compte, A*, blocages, frontières.
	_known_count = 0
	for i in CELLS:
		if (flags[i] & F_KNOWN) != 0:
			_known_count += 1
		if bump_time[i] > 0.0:
			_bumped[i] = true
		if (flags[i] & F_KNOWN) != 0 or bump_time[i] > 0.0 or passable[i] < 0.5:
			_refresh(i)
	for i in CELLS:
		if (flags[i] & F_KNOWN) != 0:
			_update_frontier(i)
	return true
