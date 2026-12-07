extends LumiTest
## Carte cognitive : contournement d'un obstacle découvert et de l'eau profonde, pente,
## blocages, frontières qui diminuent, coût de sol appris, visites, sérialisation, coût.

var _t := [1000.0]


func _map() -> CognitiveMap:
	var m := CognitiveMap.new()
	m.time_source = func() -> float: return _t[0]
	return m


func _fill(m: CognitiveMap, x0: int, z0: int, x1: int, z1: int, cls := 0, h := 0.3, wd := 0.0) -> void:
	for z in range(z0, z1):
		for x in range(x0, x1):
			m.observe_cell(x + 0.5, z + 0.5, cls, h, wd)


## Nombre d'échantillons (tous les 0,2 m) du chemin qui satisfont pred.
func _count_along(path: PackedVector3Array, pred: Callable) -> int:
	var n := 0
	for k in range(1, path.size()):
		var a := path[k - 1]
		var b := path[k]
		var steps := maxi(int(ceil(Vector2(b.x - a.x, b.z - a.z).length() / 0.2)), 1)
		for s in steps + 1:
			if pred.call(a.lerp(b, float(s) / steps)):
				n += 1
	return n


func run() -> void:
	# 1) Obstacle découvert : le chemin direct devient un contournement.
	var m := _map()
	_fill(m, -20, -15, 20, 15)
	var a := Vector3(-15, 0.3, 0.5)
	var b := Vector3(15, 0.3, 0.5)
	var p0 := m.plan(a, b)
	check(p0.size() == 2, "terrain libre : ligne droite, points alignés supprimés (%d points)" % p0.size())
	for z in range(-10, 11):
		m.observe_obstacle(0.5, z + 0.5, 0.3, 1.2)
	check(m.is_solid(Vector3(0.5, 0, 3.5)), "obstacle vu (1,2 m) = cellule solide")
	var p1 := m.plan(a, b)
	check(not p1.is_empty(), "un chemin existe malgré le mur")
	check(_count_along(p1, func(p: Vector3) -> bool: return m.is_solid(p)) == 0, "le chemin ne traverse aucune cellule solide")
	check(CognitiveMap.path_length(p1) > 33.0, "le chemin contourne le mur (%.1f m > 33)" % CognitiveMap.path_length(p1))
	check(absf(p1[p1.size() - 1].x - 15.0) < 0.01 and p1[0].distance_to(Vector3(-15, 0.3, 0.5)) < 0.01, "départ et arrivée exacts")
	m.observe_obstacle(5.5, 0.5, 0.3, 0.15)
	check(not m.is_solid(Vector3(5.5, 0, 0.5)), "obstacle bas (0,15 m) : franchissable")
	# Blocage heurté : solide, puis oublié après BUMP_TTL.
	m.mark_blocked(Vector3(-5.5, 0, 0.5), "objet")
	check(m.is_solid(Vector3(-5.5, 0, 0.5)) and m.bump_reason(Vector3(-5.5, 0, 0.5)) == "objet", "blocage heurté = solide (raison gardée)")
	_t[0] += CognitiveMap.BUMP_TTL + 1.0
	m.plan(a, b)
	check(not m.is_solid(Vector3(-5.5, 0, 0.5)), "blocage oublié après %d s" % int(CognitiveMap.BUMP_TTL))

	# 2) Eau profonde (> 0,32 m) contournée, eau peu profonde praticable, pente forte solide.
	var w := _map()
	_fill(w, -20, -15, 20, 15)
	for i in 8:     # observations répétées (moyenne glissante sur la cellule)
		_fill(w, -4, -6, 4, 6, 9, -0.5, 0.6)
		_fill(w, -10, -15, -8, 15, 8, 0.1, 0.2)
	check(w.is_solid(Vector3(0.5, 0, 0.5)), "eau de 0,6 m = solide")
	check(not w.is_solid(Vector3(-9.5, 0, 0.5)), "eau de 0,2 m = praticable")
	var pw := w.plan(Vector3(-15, 0.3, 0.5), Vector3(15, 0.3, 0.5))
	var wet := _count_along(pw, func(p: Vector3) -> bool: return w.is_solid(p))
	check(not pw.is_empty() and wet == 0, "le chemin contourne l'eau profonde (%d échantillons mouillés)" % wet)
	check(_count_along(pw, func(p: Vector3) -> bool: return w.ground_class_at(p) == 8) > 0, "le chemin traverse l'eau peu profonde")
	for i in 8:
		w.observe_cell(12.5, 12.5, 6, 1.6, 0.0)
	check(w.is_solid(Vector3(12.5, 0, 12.5)) and w.is_solid(Vector3(12.5, 0, 11.5)), "marche de 1,3 m = pente forte, solide")
	check(not pw.is_empty() and absf(pw[1].y - 0.3) < 0.01, "hauteurs du chemin = sol estimé")

	# 3) Frontières : enclos de 20 m exploré du centre vers les bords.
	var f := _map()
	for k in range(-10, 11):
		for c in [Vector2(k, -10), Vector2(k, 10), Vector2(-10, k), Vector2(10, k)]:
			f.observe_obstacle(c.x + 0.5, c.y + 0.5, 0.3, 1.0)
	var counts := []
	for r in [3, 6, 9, 11, 13, 15]:
		for z in range(-9, 10):
			for x in range(-9, 10):
				if Vector2(x, z).length() <= r:
					f.observe_cell(x + 0.5, z + 0.5, 0, 0.3, 0.0)
		counts.append(f.frontier_count())
	var fr := []
	f.frontier_count()
	print("  frontières (cellules) selon le rayon exploré 3/6/9/11/13/15 m : ", counts)
	check(counts[2] > counts[3] and counts[3] > counts[4] and counts[5] == 0, "les frontières diminuent quand on explore et disparaissent (%s)" % str(counts))
	var g := _map()
	_fill(g, -3, -3, 3, 3)
	_fill(g, 10, -3, 12, 3)
	fr = g.frontiers(Vector3(0.5, 0, 0.5), 8)
	check(fr.size() >= 2, "frontières regroupées (%d groupes)" % fr.size())
	var ok_fr := true
	for p in fr:
		ok_fr = ok_fr and g.is_known(p) and not g.is_solid(p)
	check(ok_fr, "chaque frontière est une cellule connue praticable")
	var cl := g.frontier_clusters(Vector3(0.5, 0, 0.5), 8)
	check(cl[0]["score"] >= cl[cl.size() - 1]["score"] and cl[0]["dist"] < 6.0, "frontières triées : la plus proche et riche d'abord")

	# 4) Coût appris : après des traversées lentes de la boue, le plan l'évite (détour raisonnable).
	var c := _map()
	_fill(c, -15, -10, 15, 10)
	_fill(c, -3, -10, 3, 6, 4)
	var s := Vector3(-10, 0.3, 0.5)
	var e := Vector3(10, 0.3, 0.5)
	var mud := func(p: Vector3) -> bool: return c.ground_class_at(p) == 4
	var before := _count_along(c.plan(s, e), mud)
	for i in 40:
		c.record_traversal(4, 0.4)
		c.record_traversal(0, 1.0)
	check(c.learned_speed(4) < 0.5 and c.learned_speed(0) > 0.95, "vitesses apprises : boue %.2f, herbe %.2f" % [c.learned_speed(4), c.learned_speed(0)])
	var pc := c.plan(s, e)
	var after := _count_along(pc, mud)
	check(before > 0 and after == 0, "le plan évite la boue après apprentissage (%d -> %d échantillons)" % [before, after])
	var c2 := _map()
	_fill(c2, -15, -40, 15, 40)
	_fill(c2, -3, -40, 3, 40, 4)
	for i in 40:
		c2.record_traversal(4, 0.4)
	check(_count_along(c2.plan(s, e), func(p: Vector3) -> bool: return c2.ground_class_at(p) == 4) > 0, "sans détour raisonnable, la boue reste traversée")

	# 5) Visites.
	c.visit(Vector3(0.5, 0, 0.5))
	c.visit(Vector3(0.6, 0, 0.4))
	c.visit(Vector3(1.5, 0, 0.5))
	c.visit(Vector3(0.5, 0, 0.5))
	check(c.visits_at(Vector3(0.5, 0, 0.5)) == 2 and c.last_visit_at(Vector3(0.5, 0, 0.5)) == _t[0], "visites comptées à l'entrée dans la cellule")

	# 5 bis) Ne jamais s'enfermer : la cellule où se tient Lumi n'est jamais marquée solide, une
	# marque est effacée quand il traverse la cellule, un départ marqué part de la cellule libre voisine.
	var k := _map()
	_fill(k, -10, -10, 10, 10)
	k.visit(Vector3(0.5, 0, 0.5))
	k.mark_blocked(Vector3(0.9, 0, 0.2), "objet")
	k.observe_obstacle(0.2, 0.8, 0.3, 1.2)
	check(not k.is_solid(Vector3(0.5, 0, 0.5)), "blocage et obstacle dans la cellule de Lumi : jamais solide")
	k.mark_blocked(Vector3(3.5, 0, 0.5), "objet")
	k.observe_obstacle(4.5, 0.5, 0.3, 1.2)
	check(k.is_solid(Vector3(3.5, 0, 0.5)) and k.is_solid(Vector3(4.5, 0, 0.5)), "ailleurs, blocage et obstacle restent solides")
	k.visit(Vector3(3.5, 0, 0.5))
	k.visit(Vector3(4.5, 0, 0.5))
	check(not k.is_solid(Vector3(3.5, 0, 0.5)) and not k.is_solid(Vector3(4.5, 0, 0.5)) and k.bump_reason(Vector3(3.5, 0, 0.5)) == "",
		"cellules traversées : blocage effacé, obstacle affaibli")
	k.visit(Vector3(-5.5, 0, -5.5))
	k.observe_obstacle(4.5, 0.5, 0.3, 1.2)
	check(k.is_solid(Vector3(4.5, 0, 0.5)), "une nouvelle preuve d'obstacle rétablit la marque")
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			k.mark_blocked(Vector3(-4.5 + dx, 0, 5.5 + dz), "objet")
	var esc := k.plan(Vector3(-4.5, 0.3, 5.5), Vector3(5.5, 0.3, 5.5))
	check(k.is_solid(Vector3(-4.5, 0, 5.5)) and not esc.is_empty(), "départ enfermé (cellule et 8 voisines marquées) : un chemin existe")
	check(esc.size() >= 3 and not k.is_solid(esc[1]) and _count_along(esc.slice(1), func(p: Vector3) -> bool: return k.is_solid(p)) == 0,
		"le chemin passe par la cellule libre la plus proche puis n'entre dans aucune cellule solide")

	# 6) Sérialisation : aller-retour identique (en mémoire et via JSON).
	c.mark_blocked(Vector3(8.5, 0, 8.5), "mur")
	var d1 := c.to_dict()
	var c3 := _map()
	check(c3.from_dict(d1), "from_dict accepte to_dict")
	var j1 := JSON.stringify(d1, "", true, true)
	check(JSON.stringify(c3.to_dict(), "", true, true) == j1, "aller-retour identique (%d octets)" % j1.length())
	var c4 := _map()
	c4.from_dict(JSON.parse_string(j1))
	check(JSON.stringify(c4.to_dict(), "", true, true) == j1, "aller-retour identique via JSON")
	check(c3.plan(s, e) == pc and c3.frontiers(s, 8) == c.frontiers(s, 8) and c3.known_fraction() == c.known_fraction() \
			and c3.learned_speed(4) == c.learned_speed(4) and c3.is_solid(Vector3(8.5, 0, 8.5)), "carte restaurée : mêmes plans, frontières, vitesses, blocages")
	check(not c3.from_dict({"format": "autre"}) and c3.known_fraction() == 0.0, "format invalide refusé (carte vierge)")

	# 7) Coût.
	var big := _map()
	var t0 := Time.get_ticks_usec()
	_fill(big, -60, -60, 60, 60)
	var obs_us := float(Time.get_ticks_usec() - t0) / 14400.0
	t0 = Time.get_ticks_usec()
	var long := big.plan(Vector3(-55, 0, -55), Vector3(55, 0, 55))
	var plan_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	t0 = Time.get_ticks_usec()
	big.frontiers(Vector3.ZERO, 8)
	var fr_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	print("  coût : observe_cell %.1f µs, plan 155 m %.2f ms, frontières %.2f ms" % [obs_us, plan_ms, fr_ms])
	check(not long.is_empty() and plan_ms < 50.0, "plan sur toute la carte < 50 ms")
