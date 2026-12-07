extends LumiTest
## Objectifs moteurs (architecture §12) avec le vrai monde, le vrai corps et l'esprit réel :
## - M1 (complément de test_creature, qui couvre déjà le saut avec Δy mesuré et la montée sur une
##   souche dans un monde factice) : montée d'une vraie pente, tronc et murs du nid infranchissables ;
## - M5 : sauts répétés sur une souche, contexte et récompense calculés par l'esprit (start_jump),
##   politique JumpSkill : réussite des 10 premiers vs des 10 derniers essais ;
## - M6 : trajets répétés A <-> B dont la ligne droite traverse de la boue alors qu'un détour existe ;
##   le coût de la boue est appris par la CognitiveMap (vitesse obtenue), le temps baisse.
## L'esprit est désactivé (enabled = false) : le test appelle lui-même la perception, sans décision.
## Graines fixes : monde généré, esprit (20261207), tirages du test (SEED).

const SEED := 5
const JUMPS := 36

var world = null
var creature = null
var mind = null
var store: MemoryStore
var rng := RandomNumberGenerator.new()


func run() -> void:
	rng.seed = SEED
	var dir := "user://lumi/test/motor_%d" % OS.get_process_id()
	store = MemoryStore.new()
	check(store.open(dir + "/lumi.db"), "base temporaire ouverte")
	var clock: Node = root.get_node("SimClock")
	clock.call("set_world_time", floor(float(clock.get("world_time")) / 86400.0) * 86400.0 + 10.0 * 3600.0)
	world = load("res://src/world/world.gd").new()
	root.add_child(world)
	world.build({})
	creature = load("res://src/creature/creature.gd").new()
	world.add_child(creature)
	creature.setup(world)
	creature.teleport(world.spawn_point())
	mind = load("res://src/mind/mind.gd").new()
	root.add_child(mind)
	mind.setup(world, creature, store)
	mind.enabled = false
	await physics_frames(10)
	await _m1_slope()
	await _m1_trunk()
	await _m1_nest()
	await _m5_jumps()
	await _m6_ground_costs()
	mind.teardown()
	mind.queue_free()
	store.close()
	_rm(ProjectSettings.globalize_path(dir))


# --- Outils -------------------------------------------------------------------------------------------

func _place(p: Vector3, toward: Vector3) -> void:
	var to := toward - p
	creature.teleport(Vector3(p.x, world.height_at(p.x, p.z) + 0.03, p.z), atan2(-to.x, -to.z))
	await physics_frames(15)


## Perception à 5 Hz pendant `secs` secondes de physique ; `each` est appelé à chaque image.
func _live(secs: float, each := Callable()) -> void:
	var n := int(secs * 60.0)
	for i in n:
		await physics_frame
		if i % 12 == 0:
			mind.proprio = creature.get_proprio()
			mind.perception.tick(0.2)
		if each.is_valid() and bool(each.call()):
			return


func _free_around(p: Vector3, r: float, min_radius := 0.0) -> bool:
	for e in world.entities_near(p, r):
		if e.present and e.radius >= min_radius:
			return false
	return true


func _dry(p: Vector3, r: float) -> bool:
	return world.water_depth_at(p.x, p.z) <= 0.0 and not world.near_water(p, r)


# --- M1 -----------------------------------------------------------------------------------------------

func _m1_slope() -> void:
	var b: Rect2 = world.walkable_bounds()
	var best := {}
	for gz in range(int(b.position.y) + 4, int(b.end.y) - 4, 2):
		for gx in range(int(b.position.x) + 4, int(b.end.x) - 4, 2):
			var p := Vector3(gx, 0, gz)
			if not _dry(p, 2.0):
				continue
			for k in 8:
				var d := Vector3(cos(TAU * k / 8.0), 0, sin(TAU * k / 8.0))
				var q := p + d * 4.0
				var rise: float = world.height_at(q.x, q.z) - world.height_at(p.x, p.z)
				if rise < 0.6 or (not best.is_empty() and rise <= float(best["rise"])):
					continue
				var ok := _dry(q, 1.0)
				for s in 8:
					var a := p + d * (0.5 * s)
					var c := a + d * 0.5
					if absf(world.height_at(c.x, c.z) - world.height_at(a.x, a.z)) > 0.5 * tan(deg_to_rad(32.0)) \
							or not _free_around(c, 1.0, 0.05):
						ok = false
						break
				if ok:
					best = {"p": p, "q": q, "rise": rise}
	if not check(not best.is_empty(), "M1 : pente praticable trouvée dans le monde"):
		return
	await _place(best["p"], best["q"])
	var y0: float = creature.global_position.y
	var res := [false, ""]
	var cb := func(ok: bool, why: String) -> void:
		res[0] = ok
		res[1] = why
		res.append(true)
	creature.arrived.connect(cb)
	creature.go_to(best["q"], "walk", 0.3)
	await _live(12.0, func() -> bool: return res.size() > 2)
	creature.arrived.disconnect(cb)
	var dy: float = creature.global_position.y - y0
	print("  M1 pente : %.2f m de dénivelé sur 4 m, arrivée %s (%s), Δy mesuré %.2f m" % [best["rise"], res[0], res[1], dy])
	check(bool(res[0]) and dy > 0.85 * float(best["rise"]), "M1 : montée d'une vraie pente (Δy = %.2f m sur %.2f m)" % [dy, best["rise"]])


func _m1_trunk() -> void:
	var tree = null
	var from := Vector3.ZERO
	var to := Vector3.ZERO
	var base: Vector3 = world.spawn_point()
	var best_d := INF
	for e in world.entities.values():
		if not (e.kind in ["tree", "big_tree", "pine", "birch", "apple_tree", "cherry_tree"]) or not e.present:
			continue
		var c: Vector3 = e.position()
		if MathX.flat_dist(c, base) > best_d:
			continue
		for k in 8:
			var d := Vector3(cos(TAU * k / 8.0), 0, sin(TAU * k / 8.0))
			var a: Vector3 = c - d * 2.2
			var z: Vector3 = c + d * 2.2
			if _dry(a, 1.0) and _dry(z, 1.0) and absf(world.height_at(a.x, a.z) - world.height_at(z.x, z.z)) < 0.4 \
					and world.entities_near(a, 1.2).size() <= 1 and world.entities_near(z, 1.2).size() <= 1:
				tree = e
				from = a
				to = z
				best_d = MathX.flat_dist(c, base)
				break
	if not check(tree != null, "M1 : arbre isolé trouvé"):
		return
	await _place(from, to)
	var blocked := []
	var cb := func(_p: Vector3, why: String) -> void: blocked.append(why)
	creature.blocked.connect(cb)
	var min_d := [INF]
	creature.go_to(to, "walk", 0.3)
	var c: Vector3 = tree.position()
	await _live(8.0, func() -> bool:
		min_d[0] = minf(min_d[0], MathX.flat_dist(creature.global_position, c))
		return false)
	creature.stop()
	var passed: bool = MathX.flat_dist(creature.global_position, to) < 0.6
	# Droit sur l'axe du tronc : impossible d'y arriver, le corps s'arrête contre l'écorce.
	await _place(from, c)
	var min2 := [INF]
	creature.go_to(c, "walk", 0.05)
	await _live(8.0, func() -> bool:
		min2[0] = minf(min2[0], MathX.flat_dist(creature.global_position, c))
		return not blocked.is_empty())
	creature.blocked.disconnect(cb)
	creature.stop()
	print("  M1 tronc (%s, r = %.2f) : traversée → contourné %s, distance min. à l'axe %.2f m ; droit sur l'axe → min. %.2f m, blocages %s"
		% [tree.kind, tree.radius, passed, min_d[0], min2[0], blocked])
	check(min_d[0] >= float(tree.radius) + 0.08 and min2[0] >= float(tree.radius) + 0.08, "M1 : Lumi ne traverse jamais le tronc (min %.2f m ≥ r + 0,08)" % minf(min_d[0], min2[0]))
	check(not blocked.is_empty() and str(blocked[blocked.size() - 1]) == "objet", "M1 : poussé contre le tronc, blocage signalé (« objet »)")


func _m1_nest() -> void:
	var nest = null
	for e in world.entities.values():
		if e.kind == "nest":
			nest = e
	if not check(nest != null, "M1 : nid présent"):
		return
	var c: Vector3 = nest.position()
	var stopped_inside := 0
	var tried := 0
	for k in 8:
		var d := Vector3(cos(TAU * k / 8.0), 0, sin(TAU * k / 8.0))
		await _place(world.spawn_point(), world.spawn_point() + d)
		var goal: Vector3 = c + d * 6.0
		var blocked := []
		var cb := func(_p: Vector3, why: String) -> void: blocked.append(why)
		creature.blocked.connect(cb)
		creature.go_to(goal, "walk", 0.3)
		await _live(9.0, func() -> bool: return not blocked.is_empty())
		creature.blocked.disconnect(cb)
		creature.stop()
		tried += 1
		var dist := MathX.flat_dist(creature.global_position, c)
		if not blocked.is_empty() and dist < float(nest.radius):
			stopped_inside += 1
	print("  M1 nid : %d directions sur %d arrêtées par les murs (Lumi reste à moins de %.2f m du centre)" % [stopped_inside, tried, nest.radius])
	check(stopped_inside >= 2, "M1 : les murs du nid bloquent Lumi (%d directions sur 8)" % stopped_inside)


# --- M5 -----------------------------------------------------------------------------------------------

func _flat_spot(radius: float, min_radius := 0.05, tol := 0.12) -> Vector3:
	var base: Vector3 = world.spawn_point()
	for r in [8.0, 10.0, 12.0, 14.0, 16.0, 18.0, 21.0, 24.0, 28.0, 32.0, 36.0, 40.0]:
		for k in 24:
			var a := TAU * k / 24.0
			var p: Vector3 = base + Vector3(cos(a), 0, sin(a)) * r
			if not _dry(p, radius + 1.0) or not _free_around(p, radius, min_radius) \
					or not world.walkable_bounds().grow(-2.0).has_point(Vector2(p.x, p.z)):
				continue
			var h0: float = world.height_at(p.x, p.z)
			var flat := true
			for j in 8:
				var b := TAU * j / 8.0
				for rr in [radius * 0.5, radius]:
					if absf(world.height_at(p.x + cos(b) * rr, p.z + sin(b) * rr) - h0) > tol:
						flat = false
			if flat:
				return p
	return Vector3.INF


func _m5_jumps() -> void:
	var spot := _flat_spot(3.0)
	if not check(spot != Vector3.INF, "M5 : terrain plat et dégagé trouvé"):
		return
	# Souche assez haute pour que le saut « moyen » du départ (apogée 0,43 m) ne suffise pas.
	var stump = null
	for i in 7:
		var s = world.spawn_entity("stump", Vector3(spot.x, world.height_at(spot.x, spot.z), spot.z))
		if s.top_height > 0.55 and s.top_height < 0.75:
			stump = s
			break
		world.consume_entity(s)
	if not check(stump != null, "M5 : souche de 0,55 à 0,75 m"):
		return
	await physics_frames(10)
	var succ: Array[int] = []
	for k in JUMPS:
		var ang := rng.randf_range(-PI, PI)
		var p: Vector3 = stump.position() + Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(1.0, 1.6)
		await _place(p, stump.position())
		await _live(0.6)
		var box := []
		var cb := func(r: Dictionary) -> void: box.append(r)
		creature.jump_finished.connect(cb)
		var why: String = mind.start_jump(null, stump.key)
		if why == "":
			await _live(5.0, func() -> bool: return not box.is_empty())
		creature.jump_finished.disconnect(cb)
		await physics_frames(20)
		var landed := str((box[0] as Dictionary).get("landed_on", "")) if not box.is_empty() else "?"
		succ.append(1 if landed == str(stump.key) else 0)
	var first := 0
	var last := 0
	for i in 10:
		first += succ[i]
		last += succ[succ.size() - 1 - i]
	print("  M5 (graine %d, souche %.2f m, %d essais) : 10 premiers %d/10, 10 derniers %d/10 ; σ %.3f ; réussites %s"
		% [SEED, stump.top_height, JUMPS, first, last, mind.jump_skill.sigma(), succ])
	check(mind.jump_skill.trial_count() == JUMPS, "M5 : %d essais enregistrés par JumpSkill" % JUMPS)
	check(last >= first + 3 and last >= 7, "M5 : réussite en nette hausse (%d/10 → %d/10)" % [first, last])
	world.consume_entity(stump)


# --- M6 -----------------------------------------------------------------------------------------------

## Peint une bande de boue (sol réel du terrain : vitesse ×0,45) sur [x0, x1] × [z0, z1].
func _paint_mud(x0: float, x1: float, z0: float, z1: float) -> void:
	var t = world.terrain   # non typé : Terrain dépend d'autoloads absents à la compilation (-s)
	var grid := int(round(sqrt(float(t.ground.size()))))
	var cell := 2.0 * WorldLayout.HALF / float(grid)
	var x := x0 + 0.25
	while x < x1:
		var z := z0 + 0.25
		while z < z1:
			var i := clampi(int((x + WorldLayout.HALF) / cell), 0, grid - 1)
			var j := clampi(int((z + WorldLayout.HALF) / cell), 0, grid - 1)
			t.ground[j * grid + i] = WorldLayout.Ground.MUD
			z += 0.5
		x += 0.5


func _m6_ground_costs() -> void:
	var c := _flat_spot(8.0, 0.3, 0.35)
	if not check(c != Vector3.INF, "M6 : grand terrain à peu près plat, sans gros objet"):
		return
	c = Vector3(floorf(c.x), 0, floorf(c.z))
	# Terrain d'essai dégagé : fleurs, champignons et cailloux de la zone retirés.
	for e in world.entities_near(c, 9.0):
		if e.present:
			world.consume_entity(e)
	_paint_mud(c.x - 3.0, c.x + 3.0, c.z - 3.0, c.z + 3.0)
	var a := Vector3(c.x - 6.5, 0, c.z + 0.5)
	var b := Vector3(c.x + 6.5, 0, c.z + 0.5)
	await _place(a, b)
	await _live(1.0)
	var times: Array[float] = []
	var muds: Array[int] = []
	var mud := WorldLayout.Ground.MUD
	for trip in 8:
		var goal := b if trip % 2 == 0 else a
		var path: PackedVector3Array = mind.plan_path(mind.self_pos(), goal, 0.3)
		var in_mud := 0
		var full := PackedVector3Array([mind.self_pos()]) + path
		for s in 40:
			var q := _along(full, s / 39.0)
			if world.ground_at(q.x, q.z) == mud:
				in_mud += 1
		var done := []
		var cb := func(ok: bool, _why: String) -> void: done.append(ok)
		creature.arrived.connect(cb)
		creature.follow_path(path, "walk")
		var t0 := 0.0
		var box := [0.0]
		await _live(60.0, func() -> bool:
			box[0] += 1.0 / 60.0
			return not done.is_empty())
		t0 = box[0]
		creature.arrived.disconnect(cb)
		times.append(t0)
		muds.append(in_mud)
		await _live(0.5)
	var first := (times[0] + times[1] + times[2]) / 3.0
	var last := (times[5] + times[6] + times[7]) / 3.0
	var tt := PackedStringArray()
	for t in times:
		tt.append("%.1f" % t)
	print("  M6 (boue 6 × 6 m, trajets de 13 m) : temps %s s ; échantillons du plan dans la boue %s ; vitesse apprise boue %.2f, herbe %.2f"
		% [", ".join(tt), muds, mind.beliefs.map.learned_speed(mud), mind.beliefs.map.learned_speed(WorldLayout.Ground.GRASS)])
	print("  M6 : 3 premiers %.1f s → 3 derniers %.1f s (%.0f %%)" % [first, last, 100.0 * (last - first) / first])
	check(muds[0] > 0 and muds[7] == 0, "M6 : le premier plan traverse la boue, le dernier la contourne")
	check(last < first * 0.92, "M6 : temps de trajet en baisse (%.1f s → %.1f s)" % [first, last])


func _along(path: PackedVector3Array, f: float) -> Vector3:
	var total := CognitiveMap.path_length(path)
	var want := total * f
	for k in range(1, path.size()):
		var l := Vector2(path[k].x - path[k - 1].x, path[k].z - path[k - 1].z).length()
		if want <= l or k == path.size() - 1:
			return path[k - 1].lerp(path[k], clampf(want / maxf(l, 1e-4), 0.0, 1.0))
		want -= l
	return path[path.size() - 1]


func _rm(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for sub in d.get_directories():
		_rm(path.path_join(sub))
	DirAccess.remove_absolute(path)
