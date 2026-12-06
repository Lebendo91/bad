class_name MeshKit
extends RefCounted
## Constructeur de maillages procéduraux (formes douces, couleurs de sommet, normales lisses).
##
## Conventions : faces avant dans le sens horaire (convention de Godot). Chaque pièce ajoutée
## partage ses sommets, donc ses normales sont lisses et le contour en coque inversée reste
## continu. L'alpha de la couleur de sommet porte un poids de balancement au vent (0..1).

var verts := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()

static var _ico_cache := {}


# --- Primitives -----------------------------------------------------------------------------

## Sphère géodésique unité orientée vers l'extérieur. Renvoie [sommets, indices].
static func icosphere(level: int) -> Array:
	if _ico_cache.has(level):
		return _ico_cache[level]
	var t := (1.0 + sqrt(5.0)) / 2.0
	var v: Array[Vector3] = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	for i in v.size():
		v[i] = v[i].normalized()
	var faces: Array = [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
		[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	for _l in level:
		var mid := {}
		var nf: Array = []
		for f in faces:
			var a: int = f[0]
			var b: int = f[1]
			var c: int = f[2]
			var ab := _midpoint(v, mid, a, b)
			var bc := _midpoint(v, mid, b, c)
			var ca := _midpoint(v, mid, c, a)
			nf.append([a, ab, ca])
			nf.append([b, bc, ab])
			nf.append([c, ca, bc])
			nf.append([ab, bc, ca])
		faces = nf
	var pv := PackedVector3Array(v)
	var pi := PackedInt32Array()
	for f in faces:
		var a: int = f[0]
		var b: int = f[1]
		var c: int = f[2]
		var n := (pv[c] - pv[a]).cross(pv[b] - pv[a])
		if n.dot(pv[a] + pv[b] + pv[c]) < 0.0:
			var tmp := b
			b = c
			c = tmp
		pi.append(a)
		pi.append(b)
		pi.append(c)
	var res := [pv, pi]
	_ico_cache[level] = res
	return res


static func _midpoint(v: Array[Vector3], cache: Dictionary, a: int, b: int) -> int:
	var key := (mini(a, b) << 20) | maxi(a, b)
	if cache.has(key):
		return cache[key]
	v.append(((v[a] + v[b]) * 0.5).normalized())
	cache[key] = v.size() - 1
	return v.size() - 1


## Bruit de valeur 3D lisse dans [0, 1].
static func noise3(p: Vector3, seed: int = 0) -> float:
	var xi := floori(p.x)
	var yi := floori(p.y)
	var zi := floori(p.z)
	var f := p - Vector3(xi, yi, zi)
	var u := f * f * (Vector3(3, 3, 3) - 2.0 * f)
	var acc := 0.0
	for dz in 2:
		for dy in 2:
			for dx in 2:
				var h := MathX.hash01((xi + dx) * 73856093 ^ (yi + dy) * 19349663 ^ (zi + dz) * 83492791 ^ seed * 2654435761)
				var w := (u.x if dx == 1 else 1.0 - u.x) * (u.y if dy == 1 else 1.0 - u.y) * (u.z if dz == 1 else 1.0 - u.z)
				acc += h * w
	return acc


static func fbm3(p: Vector3, seed: int = 0, octaves := 3) -> float:
	var total := 0.0
	var amp := 0.5
	var norm := 0.0
	var q := p
	for i in octaves:
		total += noise3(q, seed + i * 31) * amp
		norm += amp
		amp *= 0.5
		q *= 2.07
	return total / norm


# --- Ajout de pièces ------------------------------------------------------------------------

## Ellipsoïde (éventuellement déformé par du bruit) : têtes, feuillages, rochers, fruits...
func add_blob(xform: Transform3D, radii: Vector3, level: int, color_bottom: Color, color_top: Color,
		noise_amp := 0.0, noise_freq := 1.6, seed := 0, sway := false) -> void:
	var ico: Array = icosphere(level)
	var uv: PackedVector3Array = ico[0]
	var ui: PackedInt32Array = ico[1]
	var base := verts.size()
	for u in uv:
		var r := 1.0
		if noise_amp > 0.0:
			r += noise_amp * (fbm3(u * noise_freq + Vector3(seed * 0.37, seed * 0.11, seed * 0.73), seed) * 2.0 - 1.0)
		verts.append(xform * (u * radii * r))
		var c := color_bottom.lerp(color_top, clampf(u.y * 0.5 + 0.5, 0.0, 1.0))
		c.a = clampf(u.y * 0.5 + 0.5, 0.0, 1.0) if sway else 0.0
		colors.append(c)
	for i in ui:
		indices.append(base + i)


## Boîte aux arêtes arrondies (superellipsoïde) : planches, murs, table, banc...
func add_box(xform: Transform3D, size: Vector3, roundness: float, color_bottom: Color, color_top: Color, level := 2) -> void:
	var ico: Array = icosphere(level)
	var uv: PackedVector3Array = ico[0]
	var ui: PackedInt32Array = ico[1]
	var k := lerpf(9.0, 2.4, clampf(roundness, 0.0, 1.0))
	var base := verts.size()
	for u in uv:
		var kn := pow(pow(absf(u.x), k) + pow(absf(u.y), k) + pow(absf(u.z), k), 1.0 / k)
		var p := u / maxf(kn, 1e-4)
		verts.append(xform * (p * size * 0.5))
		var c := color_bottom.lerp(color_top, clampf(u.y * 0.5 + 0.5, 0.0, 1.0))
		c.a = 0.0
		colors.append(c)
	for i in ui:
		indices.append(base + i)


## Tube le long d'une courbe (tiges, troncs, cordes, branches), extrémités arrondies.
func add_tube(xform: Transform3D, points: PackedVector3Array, radii: PackedFloat32Array, sides: int,
		color_start: Color, color_end: Color, cap_start := true, cap_end := true, sway := false) -> void:
	var n := points.size()
	if n < 2:
		return
	var tangents: Array[Vector3] = []
	for i in n:
		var a := points[maxi(i - 1, 0)]
		var b := points[mini(i + 1, n - 1)]
		tangents.append((b - a).normalized())
	var ref := Vector3.UP if absf(tangents[0].dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var normal := tangents[0].cross(ref).normalized()
	var base := verts.size()
	var length_total := 0.0
	for i in range(1, n):
		length_total += points[i].distance_to(points[i - 1])
	var acc := 0.0
	for i in n:
		if i > 0:
			acc += points[i].distance_to(points[i - 1])
			var axis := tangents[i - 1].cross(tangents[i])
			if axis.length() > 1e-5:
				var ang := tangents[i - 1].angle_to(tangents[i])
				normal = normal.rotated(axis.normalized(), ang)
		var binormal := tangents[i].cross(normal).normalized()
		var tt := acc / maxf(length_total, 1e-5)
		var c := color_start.lerp(color_end, tt)
		c.a = tt if sway else 0.0
		for s in sides:
			var th := TAU * float(s) / float(sides)
			var off := (normal * cos(th) + binormal * sin(th)) * radii[i]
			verts.append(xform * (points[i] + off))
			colors.append(c)
	for i in n - 1:
		var center := xform * ((points[i] + points[i + 1]) * 0.5)
		for s in sides:
			var a := base + i * sides + s
			var b := base + i * sides + (s + 1) % sides
			var c2 := base + (i + 1) * sides + (s + 1) % sides
			var d := base + (i + 1) * sides + s
			_tri_out(a, b, c2, center)
			_tri_out(a, c2, d, center)
	if cap_start:
		_cap(base, sides, xform * (points[0] - tangents[0] * radii[0] * 0.45), color_start, sway, 0.0)
	if cap_end:
		_cap(base + (n - 1) * sides, sides, xform * (points[n - 1] + tangents[n - 1] * radii[n - 1] * 0.45), color_end, sway, 1.0)


func _cap(ring_start: int, sides: int, tip: Vector3, color: Color, sway: bool, sway_val: float) -> void:
	var ci := verts.size()
	verts.append(tip)
	var c := color
	c.a = sway_val if sway else 0.0
	colors.append(c)
	var ring_center := Vector3.ZERO
	for s in sides:
		ring_center += verts[ring_start + s]
	ring_center /= float(sides)
	var out := tip - ring_center
	for s in sides:
		var a := ring_start + s
		var b := ring_start + (s + 1) % sides
		_tri_dir(a, b, ci, out)


## Triangle orienté pour que sa normale s'éloigne de `inside`.
func _tri_out(a: int, b: int, c: int, inside: Vector3) -> void:
	var centroid := (verts[a] + verts[b] + verts[c]) / 3.0
	_tri_dir(a, b, c, centroid - inside)


## Triangle orienté pour que sa normale soit du côté de `dir`.
func _tri_dir(a: int, b: int, c: int, dir: Vector3) -> void:
	var nrm := (verts[c] - verts[a]).cross(verts[b] - verts[a])
	if nrm.dot(dir) < 0.0:
		indices.append(a)
		indices.append(c)
		indices.append(b)
	else:
		indices.append(a)
		indices.append(b)
		indices.append(c)


## Fusionne un autre constructeur (avec transformation).
func merge(other: MeshKit, xform := Transform3D.IDENTITY) -> void:
	var base := verts.size()
	for v in other.verts:
		verts.append(xform * v)
	colors.append_array(other.colors)
	for i in other.indices:
		indices.append(base + i)


func is_empty() -> bool:
	return verts.is_empty()


## Normales lisses (moyenne pondérée par l'aire des faces adjacentes).
func compute_normals() -> PackedVector3Array:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.ZERO)
	for t in range(0, indices.size(), 3):
		var a := indices[t]
		var b := indices[t + 1]
		var c := indices[t + 2]
		var nrm := (verts[c] - verts[a]).cross(verts[b] - verts[a])
		normals[a] += nrm
		normals[b] += nrm
		normals[c] += nrm
	for i in normals.size():
		var l := normals[i].length()
		normals[i] = normals[i] / l if l > 1e-9 else Vector3.UP
	return normals


func commit(mesh: ArrayMesh = null) -> ArrayMesh:
	if mesh == null:
		mesh = ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = compute_normals()
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# --- Raccourcis -----------------------------------------------------------------------------

static func xf(pos: Vector3, rot_deg := Vector3.ZERO, scl := Vector3.ONE) -> Transform3D:
	var b := Basis.from_euler(rot_deg * (PI / 180.0)).scaled(scl)
	return Transform3D(b, pos)


## Courbe de Bézier quadratique échantillonnée (tiges qui s'incurvent).
static func bezier(a: Vector3, ctrl: Vector3, b: Vector3, steps: int) -> PackedVector3Array:
	var pts := PackedVector3Array()
	for i in steps + 1:
		var t := float(i) / float(steps)
		var p := a.lerp(ctrl, t).lerp(ctrl.lerp(b, t), t)
		pts.append(p)
	return pts


static func radii_taper(count: int, r0: float, r1: float) -> PackedFloat32Array:
	var r := PackedFloat32Array()
	for i in count:
		r.append(lerpf(r0, r1, float(i) / float(maxi(count - 1, 1))))
	return r
