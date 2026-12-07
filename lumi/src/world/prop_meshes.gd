class_name PropMeshes
## Formes procédurales des objets du monde (maillages partagés et mis en cache par variante).

static var _cache := {}


static func _cached(key: String, builder: Callable) -> ArrayMesh:
	if _cache.has(key):
		return _cache[key]
	var m: ArrayMesh = builder.call()
	_cache[key] = m
	return m


static func _x(pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> Transform3D:
	return MeshKit.xf(pos, rot, scl)


# --- Végétation -----------------------------------------------------------------------------

static func tree_round(variant: int, leaf_a: Color, leaf_b: Color) -> Array:
	var key := "tree_round_%d_%s" % [variant, leaf_a.to_html()]
	if _cache.has(key):
		return _cache[key]
	var trunk := MeshKit.new()
	var lean := Vector3((MathX.hash01(variant * 3) - 0.5) * 0.4, 0.0, (MathX.hash01(variant * 5) - 0.5) * 0.4)
	var top := Vector3(lean.x, 2.3, lean.z)
	var pts := MeshKit.bezier(Vector3(0, -0.2, 0), Vector3(lean.x * 0.2, 1.2, lean.z * 0.2), top, 5)
	trunk.add_tube(Transform3D.IDENTITY, pts, MeshKit.radii_taper(pts.size(), 0.24, 0.12), 8, Palette.BARK.darkened(0.06), Palette.BARK, false, true)
	for b in 2:
		var ang := TAU * (MathX.hash01(variant * 11 + b) + b * 0.5)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var bp := MeshKit.bezier(top * 0.75, top * 0.85 + dir * 0.4 + Vector3(0, 0.35, 0), top * 0.8 + dir * 0.85 + Vector3(0, 0.75, 0), 3)
		trunk.add_tube(Transform3D.IDENTITY, bp, MeshKit.radii_taper(bp.size(), 0.07, 0.035), 6, Palette.BARK, Palette.BARK, false, true)
	var crown := MeshKit.new()
	var s := 0.9 + MathX.hash01(variant * 7) * 0.35
	crown.add_blob(_x(top + Vector3(0, 0.85, 0)), Vector3(1.55, 1.25, 1.5) * s, 2, leaf_a, leaf_b, 0.13, 1.4, variant)
	for i in 3:
		var a := TAU * (float(i) / 3.0 + MathX.hash01(variant + i * 13) * 0.2)
		var off := Vector3(cos(a) * 1.0, 0.35 - MathX.hash01(variant * 17 + i) * 0.4, sin(a) * 0.95) * s
		crown.add_blob(_x(top + Vector3(0, 0.6, 0) + off), Vector3(0.95, 0.8, 0.95) * s, 2, leaf_a.darkened(0.03), leaf_b, 0.14, 1.6, variant * 5 + i)
	var res := [trunk.commit(), crown.commit(), 2.3 + 0.85 * s]
	_cache[key] = res
	return res


static func tree_pine(variant: int) -> Array:
	var key := "tree_pine_%d" % variant
	if _cache.has(key):
		return _cache[key]
	var trunk := MeshKit.new()
	var pts := PackedVector3Array([Vector3(0, -0.2, 0), Vector3(0, 0.8, 0), Vector3(0, 1.6, 0)])
	trunk.add_tube(Transform3D.IDENTITY, pts, MeshKit.radii_taper(3, 0.2, 0.13), 7, Palette.BARK.darkened(0.1), Palette.BARK, false, true)
	var crown := MeshKit.new()
	var s := 0.85 + MathX.hash01(variant * 7) * 0.4
	var tiers := [[1.25, 1.0, 1.35], [1.0, 1.85, 1.15], [0.7, 2.65, 0.95], [0.38, 3.3, 0.7]]
	for i in tiers.size():
		var t: Array = tiers[i]
		var c0 := Palette.PINE.darkened(0.08 - i * 0.02)
		crown.add_blob(_x(Vector3(0, float(t[1]) * s, 0)), Vector3(float(t[0]), float(t[2]) * 0.55, float(t[0])) * s, 2, c0, Palette.PINE.lightened(0.08), 0.1, 1.8, variant * 3 + i)
	var res := [trunk.commit(), crown.commit(), 3.6 * s]
	_cache[key] = res
	return res


static func tree_birch(variant: int) -> Array:
	var key := "tree_birch_%d" % variant
	if _cache.has(key):
		return _cache[key]
	var trunk := MeshKit.new()
	var lean := (MathX.hash01(variant) - 0.5) * 0.5
	var pts := MeshKit.bezier(Vector3(0, -0.2, 0), Vector3(lean * 0.3, 1.5, 0), Vector3(lean, 3.0, 0.1), 6)
	trunk.add_tube(Transform3D.IDENTITY, pts, MeshKit.radii_taper(pts.size(), 0.13, 0.07), 7, Color("efe9df"), Color("f8f4ec"), false, true)
	# Marques sombres de l'écorce : petites taches.
	for i in 5:
		var y := 0.4 + i * 0.5
		var a := MathX.hash01(variant * 17 + i) * TAU
		trunk.add_blob(_x(Vector3(cos(a) * 0.11 + lean * y / 3.0, y, sin(a) * 0.11)), Vector3(0.05, 0.018, 0.05), 0, Palette.INK.lightened(0.25), Palette.INK.lightened(0.3))
	var crown := MeshKit.new()
	var top := Vector3(lean, 3.0, 0.1)
	crown.add_blob(_x(top + Vector3(0, 0.6, 0)), Vector3(1.0, 1.3, 1.0), 2, Palette.LEAF_LIGHT.darkened(0.05), Color("dceec4"), 0.15, 1.7, variant)
	crown.add_blob(_x(top + Vector3(0.45, 0.1, 0.2)), Vector3(0.7, 0.75, 0.7), 2, Palette.LEAF_LIGHT.darkened(0.08), Palette.LEAF_LIGHT, 0.15, 1.7, variant + 9)
	var res := [trunk.commit(), crown.commit(), 4.2]
	_cache[key] = res
	return res


## Buisson. dot_count : nombre de baies visibles (0 = aucune), pour refléter la cueillette.
static func bush(variant: int, leaf_a: Color, leaf_b: Color, dots: Color = Color(0, 0, 0, 0), dot_count := 14) -> ArrayMesh:
	var key := "bush_%d_%s_%s_%d" % [variant, leaf_a.to_html(), dots.to_html(), dot_count]
	return _cached(key, func():
		var m := MeshKit.new()
		var s := 0.8 + MathX.hash01(variant * 3) * 0.4
		m.add_blob(_x(Vector3(0, 0.38, 0) * s), Vector3(0.65, 0.48, 0.6) * s, 2, leaf_a, leaf_b, 0.14, 1.9, variant)
		m.add_blob(_x(Vector3(0.42, 0.28, 0.15) * s), Vector3(0.42, 0.36, 0.42) * s, 1, leaf_a, leaf_b, 0.12, 2.0, variant + 3)
		m.add_blob(_x(Vector3(-0.38, 0.26, -0.12) * s), Vector3(0.4, 0.33, 0.4) * s, 1, leaf_a, leaf_b, 0.12, 2.0, variant + 5)
		if dots.a > 0.0:
			for i in mini(dot_count, 14):
				var a := MathX.hash01(variant * 31 + i) * TAU
				var y := 0.2 + MathX.hash01(variant * 37 + i) * 0.45
				var r := 0.55 * sqrt(1.0 - pow((y - 0.38) / 0.5, 2.0)) + 0.02
				m.add_blob(_x(Vector3(cos(a) * r, y, sin(a) * r) * s), Vector3(0.045, 0.045, 0.045), 1, dots.darkened(0.08), dots.lightened(0.1))
		return m.commit())


static func fern(variant: int) -> ArrayMesh:
	return _cached("fern_%d" % variant, func():
		var m := MeshKit.new()
		for i in 6:
			var a := TAU * (float(i) / 6.0 + MathX.hash01(variant * 7 + i) * 0.1)
			var dir := Vector3(cos(a), 0, sin(a))
			var pts := MeshKit.bezier(Vector3.ZERO, dir * 0.25 + Vector3(0, 0.45, 0), dir * 0.6 + Vector3(0, 0.25, 0), 5)
			m.add_tube(Transform3D.IDENTITY, pts, MeshKit.radii_taper(pts.size(), 0.012, 0.006), 4, Palette.LEAF_DARK, Palette.LEAF, false, false, true)
			for k in range(1, 5):
				var p: Vector3 = pts[k]
				var side := dir.cross(Vector3.UP).normalized()
				for sgn in [-1.0, 1.0]:
					m.add_blob(_x(p + side * 0.05 * sgn, Vector3(0, rad_to_deg(-a), 0)), Vector3(0.05, 0.012, 0.025) * (1.2 - k * 0.15), 0, Palette.LEAF_DARK, Palette.LEAF, 0.0, 1.0, 0, true)
		return m.commit())


static func grass_tuft(variant: int, tall: bool) -> ArrayMesh:
	return _cached("tuft_%d_%s" % [variant, tall], func():
		var m := MeshKit.new()
		var blades := 5 if tall else 4
		var h := 0.5 if tall else 0.22
		for i in blades:
			var a := TAU * (float(i) / blades + MathX.hash01(variant * 5 + i) * 0.3)
			var dir := Vector3(cos(a), 0, sin(a))
			var hh := h * (0.7 + MathX.hash01(variant * 11 + i) * 0.5)
			var pts := MeshKit.bezier(dir * 0.02, dir * 0.03 + Vector3(0, hh * 0.6, 0), dir * hh * 0.45 + Vector3(0, hh, 0), 3)
			var c0 := Palette.TALL_GRASS.darkened(0.05) if tall else Palette.GRASS_DEEP
			var c1 := Palette.GRASS_LIGHT
			m.add_tube(Transform3D.IDENTITY, pts, MeshKit.radii_taper(pts.size(), 0.014 if tall else 0.012, 0.003), 3, c0, c1, false, false, true)
		return m.commit())


static func reeds(variant: int) -> ArrayMesh:
	return _cached("reeds_%d" % variant, func():
		var m := MeshKit.new()
		for i in 5:
			var a := MathX.hash01(variant * 3 + i) * TAU
			var r := MathX.hash01(variant * 7 + i) * 0.18
			var base := Vector3(cos(a) * r, 0, sin(a) * r)
			var h := 0.8 + MathX.hash01(variant * 13 + i) * 0.5
			var pts := MeshKit.bezier(base, base + Vector3(0, h * 0.6, 0), base + Vector3(0.06, h, 0.03), 3)
			m.add_tube(Transform3D.IDENTITY, pts, MeshKit.radii_taper(pts.size(), 0.015, 0.006), 4, Palette.LEAF_DARK, Palette.LEAF, false, false, true)
			if i % 2 == 0:
				var tip: Vector3 = pts[pts.size() - 1]
				m.add_blob(_x(tip + Vector3(0, -0.12, 0)), Vector3(0.03, 0.09, 0.03), 1, Palette.WOOD_DARK, Palette.WOOD, 0.0, 1.0, 0, true)
		return m.commit())


static func lily_pad(variant: int) -> ArrayMesh:
	return _cached("lily_%d" % variant, func():
		var m := MeshKit.new()
		var s := 0.35 + MathX.hash01(variant) * 0.25
		m.add_blob(_x(Vector3.ZERO), Vector3(s, 0.025, s), 2, Palette.LEAF_DARK, Palette.LEAF, 0.05, 2.0, variant)
		if variant % 3 == 0:
			for i in 6:
				var a := TAU * i / 6.0
				m.add_blob(_x(Vector3(cos(a) * 0.05, 0.06, sin(a) * 0.05), Vector3(0, rad_to_deg(-a), 25)), Vector3(0.06, 0.015, 0.03), 1, Palette.PINK, Palette.WHITE_PETAL)
			m.add_blob(_x(Vector3(0, 0.07, 0)), Vector3(0.025, 0.02, 0.025), 1, Palette.BUTTER, Palette.SUN_YELLOW)
		return m.commit())


## Fleur interactive. kind : daisy, poppy, bluebell, tulip, sunflower, lavender, dandelion.
static func flower(kind: String, variant: int, bloom := 1.0) -> ArrayMesh:
	bloom = snappedf(clampf(bloom, 0.0, 1.3), 0.1)
	var key := "flower_%s_%d_%.1f" % [kind, variant, bloom]
	return _cached(key, func():
		var m := MeshKit.new()
		var h := 0.32
		var petal := Palette.WHITE_PETAL
		var center := Palette.SUN_YELLOW
		match kind:
			"daisy":
				h = 0.3
			"poppy":
				h = 0.36
				petal = Palette.CORAL
				center = Palette.INK.lightened(0.2)
			"bluebell":
				h = 0.34
				petal = Palette.SKY_BLUE.lerp(Palette.LAVENDER, 0.4)
			"tulip":
				h = 0.38
				petal = Palette.PINK
			"sunflower":
				h = 0.95
				petal = Palette.SUN_YELLOW
				center = Palette.WOOD_DARK
			"lavender":
				h = 0.42
				petal = Palette.LAVENDER
			"dandelion":
				h = 0.3
				petal = Color("fffdf6")
		h *= 0.9 + MathX.hash01(variant) * 0.25
		var bend := Vector3((MathX.hash01(variant * 3) - 0.5) * 0.08, 0, (MathX.hash01(variant * 5) - 0.5) * 0.08)
		var top := Vector3(bend.x, h, bend.z)
		var stem := MeshKit.bezier(Vector3(0, -0.02, 0), Vector3(0, h * 0.5, 0), top, 4)
		m.add_tube(Transform3D.IDENTITY, stem, MeshKit.radii_taper(stem.size(), 0.014 if kind != "sunflower" else 0.03, 0.009), 4, Palette.LEAF_DARK, Palette.LEAF, false, false, true)
		# Feuilles.
		for i in (2 if kind != "sunflower" else 3):
			var a := TAU * (MathX.hash01(variant * 7 + i) + i * 0.5)
			var p := stem[1] + Vector3(cos(a), 0, sin(a)) * 0.045
			m.add_blob(_x(p, Vector3(0, rad_to_deg(-a), -25)), Vector3(0.06, 0.012, 0.025) * (2.0 if kind == "sunflower" else 1.0), 1, Palette.LEAF_DARK, Palette.LEAF, 0.0, 1.0, 0, true)
		# Têtes un peu exagérées (style livre illustré) pour rester lisibles à hauteur de caméra.
		var hs := 1.0 if kind == "sunflower" else 1.5
		var b := clampf(bloom, 0.3, 1.3) * hs
		if bloom < 0.15:
			# Fleur défleurie (pissenlit soufflé) : il ne reste qu'un petit réceptacle vert.
			m.add_blob(_x(top + Vector3(0, 0.01, 0)), Vector3(0.016, 0.012, 0.016), 1, Palette.LEAF_DARK, Palette.LEAF, 0.0, 1.0, 0, true)
			return m.commit()
		match kind:
			"tulip":
				for i in 4:
					var a := TAU * i / 4.0
					m.add_blob(_x(top + Vector3(cos(a) * 0.025, 0.035, sin(a) * 0.025), Vector3(rad_to_deg(sin(a)) * 0.2, rad_to_deg(-a), 12 * b)), Vector3(0.028, 0.055, 0.02) * b, 1, petal.darkened(0.05), petal.lightened(0.1), 0.0, 1.0, 0, true)
			"bluebell":
				for i in 3:
					var p := top + Vector3(0.03 * (i - 1), -0.03 * i, 0.02 * i)
					m.add_blob(_x(p), Vector3(0.028, 0.035, 0.028) * b, 1, petal.darkened(0.06), petal, 0.0, 1.0, 0, true)
			"lavender":
				for i in 7:
					m.add_blob(_x(top + Vector3(0, -0.012 * i * 1.6, 0)), Vector3(0.016, 0.014, 0.016) * (1.0 - i * 0.05) * b, 1, petal.darkened(0.08), petal, 0.0, 1.0, 0, true)
			"dandelion":
				m.add_blob(_x(top + Vector3(0, 0.035, 0)), Vector3(0.05, 0.05, 0.05) * b, 2, petal.darkened(0.03), petal, 0.18, 6.0, variant, true)
			_:
				var n := 12 if kind == "sunflower" else (5 if kind == "poppy" else 8)
				var r := 0.11 if kind == "sunflower" else (0.032 if kind == "poppy" else 0.03)
				var pl := 0.1 if kind == "sunflower" else (0.035 if kind == "poppy" else 0.028)
				var face := Basis.from_euler(Vector3(deg_to_rad(-40.0 if kind == "sunflower" else -12.0), 0, 0))
				for i in n:
					var a := TAU * i / float(n)
					var off := face * (Vector3(cos(a), 0, sin(a)) * r * b)
					m.add_blob(Transform3D(face * Basis.from_euler(Vector3(0, -a, 0)), top + Vector3(0, 0.012, 0) + off), Vector3(pl, 0.008, pl * 0.45) * b, 1, petal.darkened(0.04), petal.lightened(0.05), 0.0, 1.0, 0, true)
				m.add_blob(Transform3D(face, top + Vector3(0, 0.02, 0)), Vector3(r * 0.75, r * 0.4, r * 0.75) * hs, 1, center.darkened(0.08), center, 0.0, 1.0, 0, true)
		return m.commit())


static func mushroom(kind: String, variant: int) -> ArrayMesh:
	return _cached("mush_%s_%d" % [kind, variant], func():
		var m := MeshKit.new()
		var s := 0.8 + MathX.hash01(variant) * 0.45
		var cap := Palette.MUSHROOM_RED
		match kind:
			"glow":
				cap = Color("b9d4f0")
			"brown":
				cap = Color("d8b48f")
		var stem := PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0.07 * s, 0), Vector3(0.005, 0.13 * s, 0)])
		m.add_tube(Transform3D.IDENTITY, stem, MeshKit.radii_taper(3, 0.032 * s, 0.026 * s), 7, Palette.MUSHROOM_CREAM.darkened(0.05), Palette.MUSHROOM_CREAM, true, false)
		m.add_blob(_x(Vector3(0, 0.14 * s, 0)), Vector3(0.09, 0.055, 0.09) * s, 2, cap.darkened(0.05), cap.lightened(0.05), 0.04, 2.0, variant)
		if kind == "red":
			for i in 6:
				var a := TAU * (i / 6.0 + MathX.hash01(variant + i) * 0.1)
				var el := 0.5 + MathX.hash01(variant * 3 + i) * 0.3
				var p := Vector3(cos(a) * cos(el) * 0.085, sin(el) * 0.05 + 0.14, sin(a) * cos(el) * 0.085) * s
				m.add_blob(_x(p), Vector3(0.016, 0.008, 0.016) * s, 1, Palette.WHITE_PETAL, Palette.WHITE_PETAL)
		return m.commit())


# --- Pierres, bois ---------------------------------------------------------------------------

static func rock(variant: int, radii: Vector3) -> ArrayMesh:
	return _cached("rock_%d_%s" % [variant, radii], func():
		var m := MeshKit.new()
		m.add_blob(_x(Vector3(0, radii.y * 0.6, 0)), radii, 2, Palette.ROCK_SHADE, Palette.ROCK.lightened(0.05), 0.16, 1.3, variant)
		return m.commit())


static func pebble(variant: int) -> ArrayMesh:
	return _cached("pebble_%d" % variant, func():
		var m := MeshKit.new()
		var c := Palette.vary(Palette.ROCK, variant * 13, 0.12)
		if variant % 3 == 1:
			c = Palette.SAND.darkened(0.08)
		m.add_blob(Transform3D.IDENTITY, Vector3(0.07, 0.045, 0.058), 1, c.darkened(0.06), c.lightened(0.05), 0.12, 2.0, variant)
		return m.commit())


static func stump(variant: int, height: float, radius: float) -> ArrayMesh:
	return _cached("stump_%d_%.2f_%.2f" % [variant, height, radius], func():
		var m := MeshKit.new()
		var pts := PackedVector3Array([Vector3(0, -0.1, 0), Vector3(0, height * 0.5, 0), Vector3(0, height - 0.02, 0)])
		m.add_tube(Transform3D.IDENTITY, pts, PackedFloat32Array([radius * 1.12, radius * 1.0, radius * 0.97]), 10, Palette.BARK.darkened(0.08), Palette.BARK, false, false)
		# Dessus clair (anneaux de croissance suggérés par deux disques).
		m.add_blob(_x(Vector3(0, height - 0.02, 0)), Vector3(radius * 0.97, 0.035, radius * 0.97), 2, Palette.WOOD_LIGHT, Palette.WOOD_LIGHT.lightened(0.05))
		m.add_blob(_x(Vector3(0, height + 0.012, 0)), Vector3(radius * 0.55, 0.012, radius * 0.55), 1, Palette.WOOD.lightened(0.04), Palette.WOOD.lightened(0.04))
		for i in 3:
			var a := TAU * (i / 3.0 + MathX.hash01(variant + i) * 0.15)
			var dir := Vector3(cos(a), 0, sin(a))
			var rp := MeshKit.bezier(dir * radius * 0.8 + Vector3(0, 0.15, 0), dir * radius * 1.2 + Vector3(0, 0.05, 0), dir * radius * 1.6 + Vector3(0, -0.06, 0), 3)
			m.add_tube(Transform3D.IDENTITY, rp, MeshKit.radii_taper(rp.size(), 0.07, 0.03), 5, Palette.BARK.darkened(0.08), Palette.BARK, false, true)
		return m.commit())


static func log_mesh(variant: int, length: float, radius: float) -> ArrayMesh:
	return _cached("log_%d" % variant, func():
		var m := MeshKit.new()
		var pts := PackedVector3Array([Vector3(-length * 0.5, 0, 0), Vector3(0, 0.02, 0), Vector3(length * 0.5, 0, 0)])
		m.add_tube(Transform3D.IDENTITY, pts, PackedFloat32Array([radius, radius * 1.03, radius * 0.95]), 9, Palette.BARK.darkened(0.06), Palette.BARK, false, false)
		for sgn in [-1.0, 1.0]:
			m.add_blob(_x(Vector3(sgn * length * 0.5, 0, 0)), Vector3(0.03, radius * 0.96, radius * 0.96), 2, Palette.WOOD_LIGHT, Palette.WOOD_LIGHT)
		m.add_blob(_x(Vector3(length * 0.15, radius * 0.95, 0)), Vector3(0.12, 0.05, 0.09), 1, Palette.LEAF_DARK, Palette.LEAF)
		return m.commit())


static func leaf_pile(variant: int) -> ArrayMesh:
	return _cached("leafpile_%d" % variant, func():
		var m := MeshKit.new()
		var cols := [Palette.PEACH, Palette.BUTTER, Palette.CORAL, Palette.WOOD_LIGHT]
		m.add_blob(_x(Vector3(0, 0.08, 0)), Vector3(0.55, 0.2, 0.5), 2, Palette.WOOD.lightened(0.05), Palette.PEACH, 0.15, 2.4, variant)
		for i in 26:
			var a := MathX.hash01(variant * 7 + i) * TAU
			var r := sqrt(MathX.hash01(variant * 11 + i)) * 0.5
			var y := 0.2 * sqrt(maxf(0.0, 1.0 - r * r / 0.3)) + 0.02
			var c: Color = cols[i % cols.size()]
			m.add_blob(_x(Vector3(cos(a) * r, y, sin(a) * r), Vector3(MathX.hash01(i) * 50 - 25, a * 50.0, 0)), Vector3(0.07, 0.01, 0.045), 0, c.darkened(0.05), c)
		return m.commit())


# --- Petits objets ---------------------------------------------------------------------------

static func apple() -> ArrayMesh:
	return _cached("apple", func():
		var m := MeshKit.new()
		m.add_blob(Transform3D.IDENTITY, Vector3(0.058, 0.052, 0.058), 2, Palette.APPLE_RED.darkened(0.06), Palette.APPLE_RED.lightened(0.08))
		var st := PackedVector3Array([Vector3(0, 0.04, 0), Vector3(0.005, 0.07, 0), Vector3(0.012, 0.085, 0)])
		m.add_tube(Transform3D.IDENTITY, st, MeshKit.radii_taper(3, 0.006, 0.004), 4, Palette.WOOD_DARK, Palette.WOOD_DARK, false, true)
		m.add_blob(_x(Vector3(0.025, 0.075, 0), Vector3(0, 0, -30)), Vector3(0.025, 0.006, 0.012), 0, Palette.LEAF, Palette.LEAF_LIGHT)
		return m.commit())


static func ball() -> ArrayMesh:
	return _cached("ball", func():
		var m := MeshKit.new()
		var ico: Array = MeshKit.icosphere(3)
		var uv: PackedVector3Array = ico[0]
		var ui: PackedInt32Array = ico[1]
		for u in uv:
			m.verts.append(u * 0.13)
			var stripe := sin(atan2(u.x, u.z) * 3.0)
			var c := Palette.APPLE_RED.lerp(Palette.PAPER_LIGHT, smoothstep(-0.15, 0.15, stripe))
			if absf(u.y) > 0.93:
				c = Palette.BUTTER
			c.a = 0.0
			m.colors.append(c)
		m.indices = ui.duplicate()
		return m.commit())


static func teacup() -> ArrayMesh:
	return _cached("teacup", func():
		var m := MeshKit.new()
		var pts := PackedVector3Array([Vector3(0, 0.0, 0), Vector3(0, 0.03, 0), Vector3(0, 0.06, 0)])
		m.add_tube(Transform3D.IDENTITY, pts, PackedFloat32Array([0.03, 0.04, 0.045]), 10, Palette.PAPER_LIGHT, Palette.PAPER_LIGHT, true, true)
		m.add_blob(_x(Vector3(0, 0.062, 0)), Vector3(0.04, 0.006, 0.04), 1, Palette.WOOD_DARK, Palette.WOOD)
		var hp := MeshKit.bezier(Vector3(0.04, 0.05, 0), Vector3(0.075, 0.035, 0), Vector3(0.038, 0.015, 0), 4)
		m.add_tube(Transform3D.IDENTITY, hp, MeshKit.radii_taper(hp.size(), 0.007, 0.007), 4, Palette.PAPER_LIGHT, Palette.PAPER_LIGHT, true, true)
		m.add_blob(_x(Vector3(0, -0.002, 0)), Vector3(0.06, 0.006, 0.06), 1, Palette.PINK, Palette.PINK.lightened(0.1))
		return m.commit())


static func watering_can() -> ArrayMesh:
	return _cached("watering_can", func():
		var m := MeshKit.new()
		m.add_box(_x(Vector3(0, 0.09, 0)), Vector3(0.16, 0.17, 0.12), 0.55, Palette.MINT.darkened(0.08), Palette.MINT)
		var sp := MeshKit.bezier(Vector3(0.07, 0.07, 0), Vector3(0.15, 0.1, 0), Vector3(0.21, 0.17, 0), 4)
		m.add_tube(Transform3D.IDENTITY, sp, MeshKit.radii_taper(sp.size(), 0.02, 0.012), 6, Palette.MINT.darkened(0.08), Palette.MINT, false, true)
		m.add_blob(_x(Vector3(0.215, 0.175, 0), Vector3(0, 0, -40)), Vector3(0.025, 0.012, 0.025), 1, Palette.MINT.darkened(0.12), Palette.MINT)
		var hp := MeshKit.bezier(Vector3(-0.06, 0.17, 0), Vector3(-0.02, 0.28, 0), Vector3(0.05, 0.17, 0), 5)
		m.add_tube(Transform3D.IDENTITY, hp, MeshKit.radii_taper(hp.size(), 0.012, 0.012), 5, Palette.MINT.darkened(0.1), Palette.MINT, true, true)
		return m.commit())


static func bucket() -> ArrayMesh:
	return _cached("bucket", func():
		var m := MeshKit.new()
		var pts := PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0.09, 0), Vector3(0, 0.16, 0)])
		m.add_tube(Transform3D.IDENTITY, pts, PackedFloat32Array([0.075, 0.085, 0.095]), 10, Palette.SKY_BLUE.darkened(0.06), Palette.SKY_BLUE, true, true)
		m.add_blob(_x(Vector3(0, 0.163, 0)), Vector3(0.085, 0.008, 0.085), 1, Palette.SKY_BLUE.darkened(0.25), Palette.SKY_BLUE.darkened(0.2))
		var hp := MeshKit.bezier(Vector3(-0.09, 0.15, 0), Vector3(0, 0.3, 0), Vector3(0.09, 0.15, 0), 6)
		m.add_tube(Transform3D.IDENTITY, hp, MeshKit.radii_taper(hp.size(), 0.006, 0.006), 4, Palette.INK, Palette.INK, true, true)
		return m.commit())


static func pinecone(variant: int) -> ArrayMesh:
	return _cached("pinecone_%d" % variant, func():
		var m := MeshKit.new()
		m.add_blob(_x(Vector3.ZERO, Vector3(0, 0, 90)), Vector3(0.035, 0.06, 0.035), 2, Palette.WOOD_DARK, Palette.WOOD, 0.22, 9.0, variant)
		return m.commit())


static func shell(variant: int) -> ArrayMesh:
	return _cached("shell_%d" % variant, func():
		var m := MeshKit.new()
		m.add_blob(_x(Vector3(0, 0.012, 0)), Vector3(0.045, 0.02, 0.04), 2, Palette.PEACH, Palette.PAPER_LIGHT, 0.1, 6.0, variant)
		return m.commit())


# --- Mobilier et constructions -------------------------------------------------------------

static func lantern_post() -> Array:
	if _cache.has("lantern"):
		return _cache["lantern"]
	var post := MeshKit.new()
	var pts := PackedVector3Array([Vector3(0, -0.1, 0), Vector3(0, 0.6, 0), Vector3(0, 1.15, 0)])
	post.add_tube(Transform3D.IDENTITY, pts, MeshKit.radii_taper(3, 0.045, 0.035), 6, Palette.WOOD_DARK, Palette.WOOD, false, true)
	var arm := MeshKit.bezier(Vector3(0, 1.1, 0), Vector3(0.12, 1.22, 0), Vector3(0.25, 1.15, 0), 4)
	post.add_tube(Transform3D.IDENTITY, arm, MeshKit.radii_taper(arm.size(), 0.022, 0.018), 5, Palette.WOOD_DARK, Palette.WOOD, true, true)
	post.add_box(_x(Vector3(0.25, 0.98, 0)), Vector3(0.14, 0.04, 0.14), 0.5, Palette.INK.lightened(0.15), Palette.INK.lightened(0.2))
	post.add_box(_x(Vector3(0.25, 0.79, 0)), Vector3(0.12, 0.03, 0.12), 0.5, Palette.INK.lightened(0.15), Palette.INK.lightened(0.2))
	var core := MeshKit.new()
	core.add_box(_x(Vector3(0.25, 0.885, 0)), Vector3(0.1, 0.16, 0.1), 0.65, Palette.BUTTER, Palette.PAPER_LIGHT)
	var res := [post.commit(), core.commit()]
	_cache["lantern"] = res
	return res


static func chime_post() -> ArrayMesh:
	return _cached("chime", func():
		var m := MeshKit.new()
		var pts := PackedVector3Array([Vector3(0, -0.1, 0), Vector3(0, 0.7, 0), Vector3(0, 1.3, 0)])
		m.add_tube(Transform3D.IDENTITY, pts, MeshKit.radii_taper(3, 0.04, 0.032), 6, Palette.WOOD_DARK, Palette.WOOD, false, true)
		var arm := MeshKit.bezier(Vector3(0, 1.25, 0), Vector3(0.15, 1.35, 0), Vector3(0.28, 1.3, 0), 4)
		m.add_tube(Transform3D.IDENTITY, arm, MeshKit.radii_taper(arm.size(), 0.02, 0.016), 5, Palette.WOOD_DARK, Palette.WOOD, true, true)
		for i in 3:
			var x := 0.22 + i * 0.04
			var len := 0.18 + i * 0.05
			m.add_tube(Transform3D.IDENTITY, PackedVector3Array([Vector3(x, 1.28, 0), Vector3(x, 1.28 - len, 0)]), PackedFloat32Array([0.009, 0.009]), 5, Palette.BUTTER.darkened(0.1), Palette.SUN_YELLOW, true, true)
		m.add_blob(_x(Vector3(0.26, 1.03, 0)), Vector3(0.035, 0.05, 0.035), 1, Palette.SKY_BLUE, Palette.SKY_BLUE.lightened(0.1))
		return m.commit())


static func bed() -> ArrayMesh:
	return _cached("bed", func():
		var m := MeshKit.new()
		m.add_box(_x(Vector3(0, 0.07, 0)), Vector3(0.95, 0.14, 0.62), 0.7, Palette.WOOD, Palette.WOOD_LIGHT)
		m.add_box(_x(Vector3(0, 0.17, 0)), Vector3(0.9, 0.12, 0.58), 0.95, Palette.LILAC.darkened(0.05), Palette.LILAC)
		m.add_box(_x(Vector3(0.12, 0.24, 0), Vector3(0, 0, 3)), Vector3(0.62, 0.05, 0.6), 0.9, Palette.PINK, Palette.PINK.lightened(0.08))
		m.add_blob(_x(Vector3(-0.33, 0.27, 0)), Vector3(0.12, 0.06, 0.2), 2, Palette.PAPER_LIGHT, Palette.PAPER_LIGHT)
		return m.commit())


static func table_round() -> ArrayMesh:
	return _cached("table", func():
		var m := MeshKit.new()
		m.add_blob(_x(Vector3(0, 0.42, 0)), Vector3(0.34, 0.035, 0.34), 2, Palette.WOOD, Palette.WOOD_LIGHT)
		m.add_tube(Transform3D.IDENTITY, PackedVector3Array([Vector3(0, 0.0, 0), Vector3(0, 0.2, 0), Vector3(0, 0.4, 0)]), PackedFloat32Array([0.07, 0.035, 0.04]), 7, Palette.WOOD_DARK, Palette.WOOD, true, false)
		return m.commit())


static func bench() -> ArrayMesh:
	return _cached("bench", func():
		var m := MeshKit.new()
		m.add_box(_x(Vector3(0, 0.36, 0)), Vector3(1.3, 0.07, 0.36), 0.4, Palette.WOOD, Palette.WOOD_LIGHT)
		m.add_box(_x(Vector3(0, 0.62, -0.16), Vector3(-10, 0, 0)), Vector3(1.3, 0.2, 0.05), 0.4, Palette.WOOD, Palette.WOOD_LIGHT)
		for sx in [-0.55, 0.55]:
			m.add_box(_x(Vector3(sx, 0.17, 0)), Vector3(0.07, 0.36, 0.3), 0.4, Palette.WOOD_DARK, Palette.WOOD)
			m.add_box(_x(Vector3(sx, 0.5, -0.15)), Vector3(0.06, 0.35, 0.05), 0.4, Palette.WOOD_DARK, Palette.WOOD)
		return m.commit())


static func fence_section(length: float) -> ArrayMesh:
	return _cached("fence_%.2f" % length, func():
		var m := MeshKit.new()
		var posts := maxi(2, int(round(length / 1.0)) + 1)
		for i in posts:
			var x := -length * 0.5 + length * i / float(posts - 1)
			m.add_box(_x(Vector3(x, 0.32, 0)), Vector3(0.09, 0.72, 0.09), 0.5, Palette.WOOD_DARK, Palette.WOOD_LIGHT)
			m.add_blob(_x(Vector3(x, 0.7, 0)), Vector3(0.055, 0.04, 0.055), 1, Palette.WOOD_LIGHT, Palette.WOOD_LIGHT)
		for y in [0.25, 0.5]:
			m.add_box(_x(Vector3(0, y, 0)), Vector3(length, 0.06, 0.04), 0.35, Palette.WOOD, Palette.WOOD_LIGHT)
		return m.commit())


static func bridge(length: float, width: float) -> ArrayMesh:
	return _cached("bridge", func():
		var m := MeshKit.new()
		var planks := int(length / 0.32)
		for i in planks:
			var x := -length * 0.5 + (i + 0.5) * length / planks
			var arch := 0.25 * (1.0 - pow(2.0 * x / length, 2.0))
			m.add_box(_x(Vector3(x, arch, 0), Vector3(0, (MathX.hash01(i) - 0.5) * 4.0, 0)), Vector3(0.28, 0.07, width), 0.35, Palette.WOOD, Palette.WOOD_LIGHT)
		for sz in [-width * 0.5, width * 0.5]:
			var rail := PackedVector3Array()
			for k in 7:
				var x := -length * 0.5 + length * k / 6.0
				rail.append(Vector3(x, 0.55 + 0.25 * (1.0 - pow(2.0 * x / length, 2.0)), sz))
			m.add_tube(Transform3D.IDENTITY, rail, MeshKit.radii_taper(rail.size(), 0.035, 0.035), 5, Palette.WOOD, Palette.WOOD_LIGHT, true, true)
			for k in [0, 3, 6]:
				var x := -length * 0.5 + length * float(k) / 6.0
				var arch := 0.25 * (1.0 - pow(2.0 * x / length, 2.0))
				m.add_box(_x(Vector3(x, arch + 0.25, sz)), Vector3(0.07, 0.62, 0.07), 0.5, Palette.WOOD_DARK, Palette.WOOD)
		return m.commit())


static func swing_seat() -> ArrayMesh:
	return _cached("swing_seat", func():
		var m := MeshKit.new()
		m.add_box(_x(Vector3.ZERO), Vector3(0.5, 0.05, 0.24), 0.5, Palette.WOOD, Palette.WOOD_LIGHT)
		return m.commit())


static func rope(length: float) -> ArrayMesh:
	return _cached("rope_%.2f" % length, func():
		var m := MeshKit.new()
		m.add_tube(Transform3D.IDENTITY, PackedVector3Array([Vector3(0, 0, 0), Vector3(0, -length, 0)]), PackedFloat32Array([0.012, 0.012]), 4, Palette.WOOD_LIGHT, Palette.WOOD_LIGHT, true, true)
		return m.commit())


## Géométrie du nid (repère local du nid, ouverture vers le nord −Z), partagée avec ses
## collisions (EntityFactory) et le masquage du toit par la caméra (World).
const NEST_CENTER := Vector3(0.0, 0.0, 1.0)          ## centre du plancher
const NEST_FLOOR_TOP := 0.165                         ## hauteur du plancher
const NEST_FLOOR_BOTTOM := -0.12                      ## base enterrée du plancher
const NEST_RADII_BOTTOM := Vector2(2.35, 1.8)         ## demi-axes à la base (x, z)
const NEST_RADII_TOP := Vector2(1.78, 1.24)           ## demi-axes du dessus plat (x, z)
const NEST_ROOF_CENTER := Vector3(0.0, 1.62, 1.1)
const NEST_ROOF_RADII := Vector3(2.45, 0.85, 1.95)
const NEST_ROOF_UNDERSIDE := 0.22                     ## aplatissement du dessous du dôme
const NEST_POST_HEIGHT := 1.55
const NEST_PLANK_SIZE := Vector3(0.42, 0.6, 0.07)


## Pieds des poteaux du nid (5 poteaux en arc côté sud).
static func nest_posts() -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in 5:
		var a := PI * (0.05 + 0.9 * i / 4.0)
		out.append(Vector3(cos(a) * 1.85, 0.0, 1.0 + sin(a) * 1.35))
	return out


## Planches du muret arrière (transformations dans le repère du nid).
static func nest_planks() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for i in 9:
		var a := PI * (i / 8.0)
		var p := Vector3(cos(a) * 1.95, 0.32, 1.0 + sin(a) * 1.45)
		if p.z > 1.3:
			out.append(_x(p, Vector3(0, rad_to_deg(-a) + 90.0, (MathX.hash01(i) - 0.5) * 6.0)))
	return out


## Plateau en tronc de cône elliptique (bord en pente douce, dessus plat).
static func _platform(m: MeshKit, center: Vector3, rb: Vector2, rt: Vector2, y0: float, y1: float, segs: int) -> void:
	var base := m.verts.size()
	var rings := [[rb, y0], [rt, y1], [rt * 0.62, y1 + 0.004], [rt * 0.3, y1 + 0.006]]
	for k in rings.size():
		var r: Vector2 = rings[k][0]
		var y: float = rings[k][1]
		for i in segs:
			var a := TAU * i / segs
			m.verts.append(center + Vector3(cos(a) * r.x, y, sin(a) * r.y))
			var c := Palette.WOOD_DARK if k == 0 else Palette.WOOD_LIGHT.lerp(Palette.WOOD, 0.25 * float(k % 2))
			c.a = 0.0
			m.colors.append(c)
	var tip := m.verts.size()
	m.verts.append(center + Vector3(0, y1 + 0.007, 0))
	m.colors.append(Color(Palette.WOOD_LIGHT, 0.0))
	for k in rings.size() - 1:
		for i in segs:
			var a := base + k * segs + i
			var b := base + k * segs + (i + 1) % segs
			var c := base + (k + 1) * segs + (i + 1) % segs
			var d := base + (k + 1) * segs + i
			var out := (m.verts[a] - center) * Vector3(1, 0, 1) + Vector3.UP * (0.6 if k == 0 else 4.0)
			m._tri_dir(a, b, c, out)
			m._tri_dir(a, c, d, out)
	var last := base + (rings.size() - 1) * segs
	for i in segs:
		m._tri_dir(last + i, last + (i + 1) % segs, tip, Vector3.UP)


## Le nid de Lumi : [base (plancher, poteaux, muret), toit (dôme de chaume)].
## Le toit est un maillage séparé pour pouvoir être masqué quand la caméra passe dessous.
static func nest_hut() -> Array:
	if _cache.has("nest_hut"):
		return _cache["nest_hut"]
	var m := MeshKit.new()
	_platform(m, NEST_CENTER, NEST_RADII_BOTTOM, NEST_RADII_TOP, NEST_FLOOR_BOTTOM, NEST_FLOOR_TOP, 28)
	for p in nest_posts():
		m.add_tube(Transform3D.IDENTITY, PackedVector3Array([p + Vector3(0, -0.1, 0), p + Vector3(0, 0.8, 0), p + Vector3(0, NEST_POST_HEIGHT, 0)]), MeshKit.radii_taper(3, 0.065, 0.05), 6, Palette.WOOD_DARK, Palette.WOOD, false, false)
	for i in nest_planks().size():
		var xf: Transform3D = nest_planks()[i]
		var c := Palette.vary(Palette.WOOD, i * 7, 0.05)
		m.add_box(xf, NEST_PLANK_SIZE, 0.4, c.darkened(0.06), c.lightened(0.05))
	var roof := MeshKit.new()
	var roof_c := Color("ecd6a8")
	var start := roof.verts.size()
	roof.add_blob(_x(NEST_ROOF_CENTER), NEST_ROOF_RADII, 2, roof_c.darkened(0.1), roof_c.lightened(0.05), 0.05, 2.4, 7)
	# Dessous aplati : le dôme repose sur les poteaux et laisse voir l'intérieur.
	for i in range(start, roof.verts.size()):
		var v := roof.verts[i]
		if v.y < NEST_ROOF_CENTER.y:
			v.y = NEST_ROOF_CENTER.y - (NEST_ROOF_CENTER.y - v.y) * NEST_ROOF_UNDERSIDE
			roof.verts[i] = v
	# Deux rangs de chaume dessinés (anneaux fins qui suivent le dôme).
	for k in 2:
		var dy := 0.22 + k * 0.3
		var f := sqrt(1.0 - pow(dy / NEST_ROOF_RADII.y, 2.0)) * 1.015
		var ring := PackedVector3Array()
		for i in 33:
			var a := TAU * i / 32.0
			ring.append(NEST_ROOF_CENTER + Vector3(cos(a) * NEST_ROOF_RADII.x * f, dy, sin(a) * NEST_ROOF_RADII.z * f))
		roof.add_tube(Transform3D.IDENTITY, ring, MeshKit.radii_taper(ring.size(), 0.03, 0.03), 4, roof_c.darkened(0.14), roof_c.darkened(0.14), false, false)
	roof.add_blob(_x(NEST_ROOF_CENTER + Vector3(0, NEST_ROOF_RADII.y - 0.04, 0)), Vector3(0.26, 0.2, 0.26), 1, Palette.CORAL.darkened(0.05), Palette.CORAL)
	var res := [m.commit(), roof.commit()]
	_cache["nest_hut"] = res
	return res


## Pommes accrochées dans le houppier d'un pommier (count de 0 à 4).
static func tree_apples(count: int, top: float) -> ArrayMesh:
	return _cached("tree_apples_%d_%.2f" % [count, top], func():
		var m := MeshKit.new()
		for i in clampi(count, 0, 4):
			var a := TAU * i / 4.0 + 0.4
			var p := Vector3(cos(a) * 1.25, top - 0.7 + (i % 2) * 0.35, sin(a) * 1.2)
			m.add_blob(_x(p), Vector3(0.075, 0.068, 0.075), 1, Palette.APPLE_RED.darkened(0.06), Palette.APPLE_RED.lightened(0.08))
		if count <= 0:
			# Maillage vide impossible : un point invisible au cœur du houppier.
			m.add_blob(_x(Vector3(0, top, 0)), Vector3(0.001, 0.001, 0.001), 0, Palette.LEAF, Palette.LEAF)
		return m.commit())


static func cloud(variant: int) -> ArrayMesh:
	return _cached("cloud_%d" % variant, func():
		var m := MeshKit.new()
		var n := 4 + variant % 3
		for i in n:
			var x := (i - n * 0.5) * 2.4 + MathX.hash01(variant * 3 + i) * 1.2
			var r := 2.2 + MathX.hash01(variant * 5 + i) * 1.6
			m.add_blob(_x(Vector3(x, r * 0.3, MathX.hash01(variant * 7 + i) * 1.6 - 0.8)), Vector3(r, r * 0.62, r * 0.85), 1, Color("f3efe6"), Color("fffdf8"), 0.06, 1.0, variant + i)
		return m.commit())


static func stepping_stone(variant: int) -> ArrayMesh:
	return _cached("step_%d" % variant, func():
		var m := MeshKit.new()
		m.add_blob(_x(Vector3(0, 0.0, 0)), Vector3(0.36, 0.3, 0.32), 2, Palette.ROCK_SHADE, Palette.ROCK.lightened(0.04), 0.08, 1.4, variant)
		return m.commit())
