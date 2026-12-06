class_name CreatureBody
extends Node3D
## Corps dessiné de Lumi : hiérarchie de pivots et maillages procéduraux (MeshKit).
##
## Repère local : origine au sol entre les pieds, avant = -Z, droite = +X, Y vers le haut.
## Aucun squelette : chaque pièce est un maillage lisse (normales partagées, contour continu)
## porté par un pivot que CreatureAnimator oriente à chaque image.
##
##   base ─┬─ hips ── torso (écrasement) ─┬─ ventre en haricot
##         │                              ├─ écharpe : col + nœud + pan flottant (2 segments)
##         │                              ├─ épaules → bras arrondis → mains (repères)
##         │                              └─ cou → tête (visage SDF) → pousse → feuilles + bourgeon
##         ├─ jambes G/D : tubes étirés entre la hanche et la cheville
##         └─ pieds G/D

# --- Proportions (m) ---------------------------------------------------------------------------
const HIP_H := 0.135                          ## hauteur du pivot des hanches au repos
const HIP_W := 0.05                           ## demi-écart des articulations des hanches
const FOOT_W := 0.056                         ## demi-écart des pieds au repos
const FOOT_Z := -0.006                        ## avance des pieds au repos
const FOOT_RADII := Vector3(0.043, 0.027, 0.058)
const ANKLE := Vector3(0.0, 0.03, 0.008)      ## attache de la jambe (repère du pied)
const LEG_R := 0.031
const BELLY_C := Vector3(0.0, 0.06, 0.004)    ## centre du haricot (repère du torse)
const BELLY_HALF := 0.1
const BELLY_RB := Vector2(0.112, 0.1)         ## rayons (x, z) en bas du haricot
const BELLY_RT := Vector2(0.084, 0.078)       ## rayons (x, z) en haut
const NECK := Vector3(0.0, 0.122, 0.0)        ## pivot du cou (repère du torse)
const HEAD_C := Vector3(0.0, 0.142, -0.004)   ## centre de la tête (repère du cou)
const HEAD_RADII := Vector3(0.205, 0.182, 0.19)
const SHOULDER := Vector3(0.086, 0.052, 0.002)
const ARM_LEN := 0.094
const COLLAR_Y := 0.094
const COLLAR_R := Vector2(0.104, 0.097)
const SPROUT_BASE := Vector3(0.0, 0.176, 0.012)   ## base de la pousse (repère de la tête)

const SKIN := Palette.LUMI_SKIN

var base: Node3D
var hips: Node3D
var torso: Node3D
var neck: Node3D
var head: MeshInstance3D
var sprout: Node3D
var sprout_tip: Node3D
var bud: MeshInstance3D
var bud_halo: MeshInstance3D
var scarf_tail: Array[Node3D] = []
var shoulders: Array[Node3D] = []
var arms: Array[Node3D] = []
var hands: Array[Node3D] = []
var legs: Array[MeshInstance3D] = []
var feet: Array[Node3D] = []

var face_mat: ShaderMaterial
var skin_mat: ShaderMaterial
var fine_mat: ShaderMaterial
var bud_mat: ShaderMaterial

var _leg_len := 0.1


func _init() -> void:
	name = "CreatureBody"
	_build()


# --- Construction --------------------------------------------------------------------------

func _build() -> void:
	# Matériaux propres à Lumi (copies des matériaux partagés : la teinte « mouillé » varie).
	skin_mat = Mats.toon(0.9, 0.0, 0.18).duplicate()
	fine_mat = Mats.toon(0.62, 0.0, 0.1).duplicate()
	face_mat = Mats.face(HEAD_RADII)
	face_mat.next_pass = Mats.outline(1.0)
	face_mat.set_shader_parameter("skin", _v4(SKIN))
	face_mat.set_shader_parameter("cheek", _v4(Palette.LUMI_CHEEK))
	face_mat.set_shader_parameter("hatch_strength", 0.14)
	bud_mat = Mats.glowing(Palette.LUMI_BUD, 0.0, 0.75, 0.6)

	base = _node("Base", self)
	hips = _node("Hips", base, Vector3(0, HIP_H, 0))
	torso = _node("Torso", hips)
	_mesh("Belly", torso, _belly_mesh(), skin_mat)
	_build_scarf()
	neck = _node("Neck", torso, NECK)
	head = _mesh("Head", neck, _head_mesh(), face_mat)
	head.position = HEAD_C
	_build_sprout()
	for side in 2:
		var sx := -1.0 if side == 0 else 1.0
		var sh := _node("Shoulder" + "LR"[side], torso, Vector3(SHOULDER.x * sx, SHOULDER.y, SHOULDER.z))
		shoulders.append(sh)
		var arm := _node("Arm" + "LR"[side], sh)
		arms.append(arm)
		_mesh("ArmMesh", arm, _arm_mesh(), skin_mat)
		hands.append(_node("Hand" + "LR"[side], arm, Vector3(0, -ARM_LEN, -0.004)))
		var foot := _node("Foot" + "LR"[side], base, Vector3(FOOT_W * sx, 0, FOOT_Z))
		feet.append(foot)
		_mesh("FootMesh", foot, _foot_mesh(), skin_mat)
		var leg := _mesh("Leg" + "LR"[side], base, _leg_mesh(), skin_mat)
		legs.append(leg)
	_leg_len = HIP_H - ANKLE.y
	update_legs()


func _build_scarf() -> void:
	var collar := MeshKit.new()
	var c0 := Palette.LUMI_SCARF.darkened(0.07)
	var c1 := Palette.LUMI_SCARF.lightened(0.06)
	# Col : anneau gonflé, un peu plus bas devant.
	_torus(collar, MeshKit.xf(Vector3(0, COLLAR_Y, 0.004), Vector3(-6, 0, 0)), COLLAR_R, Vector2(0.03, 0.024), 30, 10, c0, c1)
	# Nœud sur le côté avant droit et petit pan qui retombe devant.
	collar.add_blob(MeshKit.xf(Vector3(0.056, COLLAR_Y - 0.012, -0.086), Vector3(0, -30, 10)), Vector3(0.03, 0.026, 0.021), 2, c0, c1)
	collar.add_box(MeshKit.xf(Vector3(0.066, COLLAR_Y - 0.052, -0.092), Vector3(-14, -28, 8)), Vector3(0.036, 0.062, 0.014), 0.85, c0.darkened(0.03), c0, 2)
	_mesh("Collar", torso, collar.commit(), skin_mat)
	# Pan flottant à l'arrière (deux segments animés en mouvement secondaire).
	var t0 := _node("ScarfTail0", torso, Vector3(-0.038, COLLAR_Y - 0.006, 0.094))
	var seg0 := MeshKit.new()
	seg0.add_box(MeshKit.xf(Vector3(0, -0.036, 0.004)), Vector3(0.05, 0.078, 0.016), 0.8, c0, c1, 2)
	_mesh("Seg0", t0, seg0.commit(), skin_mat)
	var t1 := _node("ScarfTail1", t0, Vector3(0, -0.07, 0.004))
	var seg1 := MeshKit.new()
	seg1.add_box(MeshKit.xf(Vector3(0, -0.034, 0.0)), Vector3(0.046, 0.072, 0.015), 0.8, c0.darkened(0.04), c0, 2)
	# Petite frange en bout de pan.
	seg1.add_box(MeshKit.xf(Vector3(-0.012, -0.074, 0.0), Vector3(0, 0, 8)), Vector3(0.017, 0.022, 0.012), 0.9, Palette.LUMI_SCARF.lightened(0.1), Palette.LUMI_SCARF.lightened(0.14), 1)
	seg1.add_box(MeshKit.xf(Vector3(0.012, -0.072, 0.0), Vector3(0, 0, -8)), Vector3(0.017, 0.02, 0.012), 0.9, Palette.LUMI_SCARF.lightened(0.1), Palette.LUMI_SCARF.lightened(0.14), 1)
	_mesh("Seg1", t1, seg1.commit(), skin_mat)
	scarf_tail = [t0, t1]


func _build_sprout() -> void:
	sprout = _node("Sprout", head, SPROUT_BASE)
	var stem := MeshKit.new()
	var pts := MeshKit.bezier(Vector3(0, -0.012, 0), Vector3(-0.004, 0.03, 0.004), Vector3(0.006, 0.058, 0.0), 5)
	stem.add_tube(Transform3D.IDENTITY, pts, MeshKit.radii_taper(pts.size(), 0.0085, 0.0062), 7, Palette.LUMI_SPROUT.darkened(0.08), Palette.LUMI_SPROUT, true, true)
	_mesh("Stem", sprout, stem.commit(), fine_mat)
	sprout_tip = _node("SproutTip", sprout, Vector3(0.006, 0.05, 0.0))
	var leaves := MeshKit.new()
	_leaf(leaves, MeshKit.xf(Vector3(-0.004, 0.0, 0.0), Vector3(0, 0, 150)), 0.056, 0.025, 0.007)
	_leaf(leaves, MeshKit.xf(Vector3(0.004, -0.004, 0.0), Vector3(0, 180, 152)), 0.05, 0.023, 0.007)
	_mesh("Leaves", sprout_tip, leaves.commit(), fine_mat)
	var b := MeshKit.new()
	_egg(b, MeshKit.xf(Vector3(0, 0.017, 0)), 0.02, Vector2(0.016, 0.016), Vector2(0.008, 0.008), 2, Palette.LUMI_BUD.darkened(0.05), Palette.LUMI_BUD.lightened(0.08))
	bud = _mesh("Bud", sprout_tip, b.commit(), bud_mat)
	bud_halo = MeshInstance3D.new()
	bud_halo.name = "BudHalo"
	var q := QuadMesh.new()
	q.size = Vector2(0.15, 0.15)
	bud_halo.mesh = q
	bud_halo.material_override = Mats.glow_sprite(Palette.LUMI_BUD, 0.55, true)
	bud_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bud_halo.position = Vector3(0, 0.018, 0)
	sprout_tip.add_child(bud_halo)


# --- Maillages ---------------------------------------------------------------------------

func _head_mesh() -> ArrayMesh:
	var k := MeshKit.new()
	k.add_blob(Transform3D.IDENTITY, HEAD_RADII, 4, SKIN, SKIN)
	return k.commit()


func _belly_mesh() -> ArrayMesh:
	var k := MeshKit.new()
	_egg(k, MeshKit.xf(BELLY_C), BELLY_HALF, BELLY_RB, BELLY_RT, 3, SKIN.darkened(0.035), SKIN, 0.012)
	return k.commit()


func _arm_mesh() -> ArrayMesh:
	var k := MeshKit.new()
	# Bras court, plus large à la main (moufle sans doigts).
	_egg(k, MeshKit.xf(Vector3(0, -ARM_LEN * 0.5 + 0.006, 0)), ARM_LEN * 0.5 + 0.012, Vector2(0.034, 0.032), Vector2(0.025, 0.025), 2, SKIN.darkened(0.03), SKIN)
	return k.commit()


func _foot_mesh() -> ArrayMesh:
	var k := MeshKit.new()
	var ico: Array = MeshKit.icosphere(2)
	var uv: PackedVector3Array = ico[0]
	var ui: PackedInt32Array = ico[1]
	var c0 := SKIN.lerp(Palette.PEACH, 0.28).darkened(0.03)
	var c1 := SKIN.lerp(Palette.PEACH, 0.12)
	for u in uv:
		var p := u * FOOT_RADII
		if p.y < 0.0:
			p.y *= 0.55   # semelle aplatie
		if u.z < 0.0:
			p.x *= 1.0 + 0.12 * -u.z   # bout du pied plus rond
		k.verts.append(p + Vector3(0, FOOT_RADII.y * 0.62, -0.014))
		var c := c0.lerp(c1, u.y * 0.5 + 0.5)
		c.a = 0.0
		k.colors.append(c)
	for i in ui:
		k.indices.append(i)
	return k.commit()


func _leg_mesh() -> ArrayMesh:
	# Tube vertical de longueur 1 (étiré à la longueur voulue par l'échelle Y du nœud).
	var k := MeshKit.new()
	var pts := PackedVector3Array([Vector3(0, 0.0, 0), Vector3(0, -0.5, 0), Vector3(0, -1.0, 0)])
	k.add_tube(Transform3D.IDENTITY, pts, PackedFloat32Array([LEG_R, LEG_R * 0.97, LEG_R * 0.93]), 9, SKIN.darkened(0.04), SKIN.darkened(0.02), false, false)
	return k.commit()


# --- Mise à jour par l'animateur ---------------------------------------------------------------

## Étire chaque jambe entre l'articulation de la hanche et la cheville du pied.
func update_legs() -> void:
	for side in 2:
		var sx := -1.0 if side == 0 else 1.0
		var hip_p := base.transform.affine_inverse() * (base.transform * (hips.transform * Vector3(HIP_W * sx, -0.012, 0.004)))
		var ankle_p := feet[side].transform * ANKLE
		var d := hip_p - ankle_p
		var length := maxf(d.length(), 0.004)
		var y_axis := d / length
		var x_axis := Vector3.RIGHT - y_axis * y_axis.x
		if x_axis.length_squared() < 1e-6:
			x_axis = Vector3.FORWARD.cross(y_axis)
		x_axis = x_axis.normalized()
		var z_axis := x_axis.cross(y_axis).normalized()
		var bs := Basis(x_axis, y_axis * length, z_axis)
		legs[side].transform = Transform3D(bs, hip_p)


## Teinte « mouillé » (0 sec .. 1 trempé) et lueur nocturne du bourgeon.
func set_wetness(w: float) -> void:
	var k := clampf(w, 0.0, 1.0)
	var t := Color(1, 1, 1).lerp(Color(0.86, 0.9, 0.97), k)
	var v := Vector4(t.r, t.g, t.b, 1.0)
	skin_mat.set_shader_parameter("tint", v)
	var s := SKIN * t
	face_mat.set_shader_parameter("skin", Vector4(s.r, s.g, s.b, 1.0))


func set_face(params: Dictionary) -> void:
	for k in params:
		face_mat.set_shader_parameter(k, params[k])


# --- Géométrie -----------------------------------------------------------------------------

## Œuf / haricot : ellipsoïde dont les rayons horizontaux varient avec la hauteur.
## bulge : ventre légèrement bombé vers l'avant (-Z).
static func _egg(k: MeshKit, xform: Transform3D, half_h: float, r_bot: Vector2, r_top: Vector2,
		level: int, c_bot: Color, c_top: Color, bulge := 0.0) -> void:
	var ico: Array = MeshKit.icosphere(level)
	var uv: PackedVector3Array = ico[0]
	var ui: PackedInt32Array = ico[1]
	var start := k.verts.size()
	for u in uv:
		var t := u.y * 0.5 + 0.5
		var s := t * t * (3.0 - 2.0 * t)
		var r := r_bot.lerp(r_top, s)
		var p := Vector3(u.x * r.x, u.y * half_h, u.z * r.y)
		if bulge != 0.0 and u.z < 0.0:
			p.z += u.z * bulge * (1.0 - u.y * u.y)
		k.verts.append(xform * p)
		var c := c_bot.lerp(c_top, t)
		c.a = 0.0
		k.colors.append(c)
	for i in ui:
		k.indices.append(start + i)


## Anneau (tore elliptique) : col de l'écharpe.
static func _torus(k: MeshKit, xform: Transform3D, major: Vector2, minor: Vector2, segs: int, sides: int,
		c0: Color, c1: Color) -> void:
	var start := k.verts.size()
	var centers: Array[Vector3] = []
	for i in segs:
		var th := TAU * float(i) / float(segs)
		var dir := Vector3(cos(th), 0.0, sin(th))
		var center := Vector3(cos(th) * major.x, 0.0, sin(th) * major.y)
		centers.append(xform * center)
		for j in sides:
			var ph := TAU * float(j) / float(sides)
			var p := center + dir * cos(ph) * minor.x + Vector3.UP * sin(ph) * minor.y
			k.verts.append(xform * p)
			var c := c0.lerp(c1, sin(ph) * 0.5 + 0.5)
			c.a = 0.0
			k.colors.append(c)
	for i in segs:
		var i2 := (i + 1) % segs
		var mid := (centers[i] + centers[i2]) * 0.5
		for j in sides:
			var j2 := (j + 1) % sides
			var a := start + i * sides + j
			var b := start + i * sides + j2
			var c := start + i2 * sides + j2
			var d := start + i2 * sides + j
			k._tri_out(a, b, c, mid)
			k._tri_out(a, c, d, mid)


## Feuille : ellipsoïde effilé vers la pointe (+X local) et relevé en bout.
static func _leaf(k: MeshKit, xform: Transform3D, length: float, width: float, thick: float) -> void:
	var ico: Array = MeshKit.icosphere(2)
	var uv: PackedVector3Array = ico[0]
	var ui: PackedInt32Array = ico[1]
	var start := k.verts.size()
	var c0 := Palette.LUMI_SPROUT.darkened(0.06)
	var c1 := Palette.LUMI_SPROUT.lightened(0.1)
	for u in uv:
		var t := u.x * 0.5 + 0.5           # 0 à la base, 1 à la pointe
		var taper := 1.0 - 0.62 * t * t
		var p := Vector3(t * length, u.y * thick * (1.0 - 0.4 * t), u.z * width * 0.5 * taper)
		p.y += 0.28 * length * t * t
		k.verts.append(xform * p)
		var c := c0.lerp(c1, clampf(u.y * 0.5 + 0.5 + t * 0.2, 0.0, 1.0))
		c.a = 0.0
		k.colors.append(c)
	for i in ui:
		k.indices.append(start + i)


# --- Outils -------------------------------------------------------------------------------

static func _node(n: String, parent: Node3D, pos := Vector3.ZERO) -> Node3D:
	var nd := Node3D.new()
	nd.name = n
	nd.position = pos
	parent.add_child(nd)
	return nd


static func _mesh(n: String, parent: Node3D, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _v4(c: Color) -> Vector4:
	return Vector4(c.r, c.g, c.b, 1.0)
