class_name Terrain
extends Node3D
## Terrain du monde : champ de hauteur (1 m), carte des sols (0,5 m), maillage peint, collision.

const RES := 129          ## échantillons de hauteur par côté (pas de 1 m)
const GRID := 256         ## cellules de sol par côté (pas de 0,5 m)
const CELL := 0.5

var heights := PackedFloat32Array()
var ground := PackedByteArray()
var shade := PackedFloat32Array()       ## 1 = éclairé, < 1 = sous un grand objet
var height_texture: ImageTexture
var ground_texture: ImageTexture
var mesh_instance: MeshInstance3D
var body: StaticBody3D


func generate() -> void:
	var t0 := Time.get_ticks_msec()
	heights.resize(RES * RES)
	shade.resize(RES * RES)
	shade.fill(1.0)
	for j in RES:
		for i in RES:
			heights[j * RES + i] = WorldLayout.height_raw(i - WorldLayout.HALF, j - WorldLayout.HALF)
	ground.resize(GRID * GRID)
	var img := Image.create(GRID, GRID, false, Image.FORMAT_RGB8)
	for j in GRID:
		for i in GRID:
			var x := -WorldLayout.HALF + (i + 0.5) * CELL
			var z := -WorldLayout.HALF + (j + 0.5) * CELL
			var g := WorldLayout.ground_raw(x, z, height_at(x, z))
			ground[j * GRID + i] = g
			img.set_pixel(i, j, WorldLayout.ground_color(g, x, z))
	ground_texture = ImageTexture.create_from_image(img)
	var himg := Image.create(RES, RES, false, Image.FORMAT_RF)
	for j in RES:
		for i in RES:
			himg.set_pixel(i, j, Color(heights[j * RES + i], 0, 0))
	height_texture = ImageTexture.create_from_image(himg)
	Log.info("terrain", "terrain généré en %d ms" % (Time.get_ticks_msec() - t0))


# --- Requêtes (vérité physique du monde) ----------------------------------------------------

func height_at(x: float, z: float) -> float:
	var fx := clampf(x + WorldLayout.HALF, 0.0, RES - 1.001)
	var fz := clampf(z + WorldLayout.HALF, 0.0, RES - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var h00 := heights[j * RES + i]
	var h10 := heights[j * RES + i + 1]
	var h01 := heights[(j + 1) * RES + i]
	var h11 := heights[(j + 1) * RES + i + 1]
	# Même découpage en triangles que le maillage et la collision.
	if tx + tz <= 1.0:
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)


func normal_at(x: float, z: float) -> Vector3:
	var hl := height_at(x - 0.5, z)
	var hr := height_at(x + 0.5, z)
	var hd := height_at(x, z - 0.5)
	var hu := height_at(x, z + 0.5)
	return Vector3(hl - hr, 1.0, hd - hu).normalized()


func ground_at(x: float, z: float) -> int:
	var i := clampi(int((x + WorldLayout.HALF) / CELL), 0, GRID - 1)
	var j := clampi(int((z + WorldLayout.HALF) / CELL), 0, GRID - 1)
	return ground[j * GRID + i]


func speed_factor_at(x: float, z: float) -> float:
	return WorldLayout.SPEED[ground_at(x, z)]


func is_water(x: float, z: float) -> bool:
	var g := ground_at(x, z)
	return g == WorldLayout.Ground.SHALLOW or g == WorldLayout.Ground.DEEP


func water_depth_at(x: float, z: float) -> float:
	return maxf(0.0, WorldLayout.WATER_LEVEL - height_at(x, z))


func in_bounds(x: float, z: float, margin := 0.0) -> bool:
	return absf(x) < WorldLayout.HALF - margin and absf(z) < WorldLayout.HALF - margin


## Ombre douce d'un grand objet (arbre, maison) peinte sur le sol.
func add_shadow(center: Vector2, radius: float, strength: float) -> void:
	var r := int(ceil(radius)) + 1
	var ci := int(round(center.x + WorldLayout.HALF))
	var cj := int(round(center.y + WorldLayout.HALF))
	for j in range(maxi(cj - r, 0), mini(cj + r + 1, RES)):
		for i in range(maxi(ci - r, 0), mini(ci + r + 1, RES)):
			var d := Vector2(i - WorldLayout.HALF, j - WorldLayout.HALF).distance_to(center) / radius
			if d < 1.0:
				var k := 1.0 - WorldLayout.smooth01(d)
				shade[j * RES + i] = minf(shade[j * RES + i], 1.0 - strength * k)


# --- Construction des nœuds -----------------------------------------------------------------

func build_nodes() -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	verts.resize(RES * RES)
	normals.resize(RES * RES)
	colors.resize(RES * RES)
	uvs.resize(RES * RES)
	for j in RES:
		for i in RES:
			var k := j * RES + i
			var x := i - WorldLayout.HALF
			var z := j - WorldLayout.HALF
			verts[k] = Vector3(x, heights[k], z)
			var hl := heights[j * RES + maxi(i - 1, 0)]
			var hr := heights[j * RES + mini(i + 1, RES - 1)]
			var hd := heights[maxi(j - 1, 0) * RES + i]
			var hu := heights[mini(j + 1, RES - 1) * RES + i]
			normals[k] = Vector3(hl - hr, 2.0, hd - hu).normalized()
			colors[k] = Color(1, 1, 1, shade[k])
			uvs[k] = Vector2(float(i) / (RES - 1), float(j) / (RES - 1))
	var idx := PackedInt32Array()
	for j in RES - 1:
		for i in RES - 1:
			var a := j * RES + i
			var b := a + 1
			var c := a + RES
			var d := c + 1
			idx.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "TerrainMesh"
	mesh_instance.mesh = mesh
	var mat := Mats.terrain()
	mat.set_shader_parameter("ground_tex", ground_texture)
	mesh_instance.material_override = mat
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_instance)

	body = StaticBody3D.new()
	body.name = "TerrainBody"
	body.set_meta("ground", true)
	var shape := HeightMapShape3D.new()
	shape.map_width = RES
	shape.map_depth = RES
	shape.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	add_child(body)
