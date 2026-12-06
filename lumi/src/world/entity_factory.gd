class_name EntityFactory
## Fabrique des objets du monde : corps physique, forme, propriétés cachées, apparence.
##
## Couches physiques : 1 = décor statique et sol, 2 = objets mobiles, 3 = Lumi.

const LAYER_STATIC := 1
const LAYER_MOVABLE := 2
const LAYER_CREATURE := 4

## Apparence perceptible : couleur principale/secondaire, taille (m), rondeur, élongation,
## planéité, aspect duveteux, brillance, enraciné, lueur.
static func _look(c1: Color, c2: Color, size: float, round_: float, elong: float, flat: float,
		fuzzy := 0.0, shiny := 0.0, rooted := 0.0, glow := 0.0) -> Dictionary:
	return {"c1": c1, "c2": c2, "size": size, "round": round_, "elong": elong, "flat": flat,
		"fuzzy": fuzzy, "shiny": shiny, "rooted": rooted, "glow": glow}


static func _mesh(parent: Node3D, mesh: Mesh, mat: Material, name := "Mesh") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _static(e: WorldEntity, shape: Shape3D, offset := Vector3.ZERO) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = LAYER_STATIC
	b.collision_mask = 0
	if shape:
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = offset
		b.add_child(cs)
	e.node = b
	e.movable = false
	return b


static func _rigid(e: WorldEntity, shape: Shape3D, mass: float, bounce: float, friction: float, offset := Vector3.ZERO) -> RigidBody3D:
	var b := RigidBody3D.new()
	b.collision_layer = LAYER_MOVABLE
	b.collision_mask = LAYER_STATIC | LAYER_MOVABLE | LAYER_CREATURE
	b.mass = mass
	var pm := PhysicsMaterial.new()
	pm.bounce = bounce
	pm.friction = friction
	b.physics_material_override = pm
	b.linear_damp = 0.25
	b.angular_damp = 0.6
	b.continuous_cd = false
	b.can_sleep = true
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = offset
	b.add_child(cs)
	e.node = b
	e.movable = true
	return b


static func _sphere(r: float) -> SphereShape3D:
	var s := SphereShape3D.new()
	s.radius = r
	return s


static func _cyl(r: float, h: float) -> CylinderShape3D:
	var s := CylinderShape3D.new()
	s.radius = r
	s.height = h
	return s


static func _box(size: Vector3) -> BoxShape3D:
	var s := BoxShape3D.new()
	s.size = size
	return s


static func create(kind: String, variant: int) -> WorldEntity:
	var e := WorldEntity.new()
	e.kind = kind
	var outline := Mats.toon(1.0)
	var thin := Mats.toon(0.65)
	var fine := Mats.toon(0.5, 0.05)
	match kind:
		# --- Petits objets mobiles -----------------------------------------------------------
		"ball":
			var b := _rigid(e, _sphere(0.13), 0.25, 0.62, 0.7)
			_mesh(b, PropMeshes.ball(), outline)
			e.radius = 0.13
			e.props = {"rigid": 0.35, "buoyancy": 0.95, "resonance": 0.25, "sound": "thump", "mass": 0.25}
			e.look = _look(Palette.APPLE_RED, Palette.PAPER_LIGHT, 0.13, 1.0, 0.0, 0.0, 0.0, 0.45)
		"pebble":
			var b := _rigid(e, _sphere(0.052), 0.35, 0.12, 0.8)
			_mesh(b, PropMeshes.pebble(variant), thin)
			e.radius = 0.06
			e.props = {"rigid": 1.0, "buoyancy": 0.0, "resonance": 0.4, "sound": "clack", "mass": 0.35}
			var c := Palette.vary(Palette.ROCK, variant * 13, 0.12)
			e.look = _look(c, c.darkened(0.1), 0.06, 0.75, 0.15, 0.4, 0.0, 0.25)
		"apple":
			var b := _rigid(e, _sphere(0.055), 0.15, 0.2, 0.9)
			_mesh(b, PropMeshes.apple(), thin)
			e.radius = 0.06
			e.props = {"rigid": 0.5, "buoyancy": 0.8, "edible": 0.35, "taste": 0.8, "fragrance": 0.35, "resonance": 0.1, "sound": "thud", "mass": 0.15}
			e.look = _look(Palette.APPLE_RED, Palette.LEAF, 0.06, 0.95, 0.05, 0.05, 0.0, 0.6)
		"pinecone":
			var b := _rigid(e, _sphere(0.04), 0.05, 0.3, 0.9)
			_mesh(b, PropMeshes.pinecone(variant), thin)
			e.radius = 0.05
			e.props = {"rigid": 0.6, "buoyancy": 0.9, "taste": -0.6, "resonance": 0.15, "sound": "clack", "mass": 0.05}
			e.look = _look(Palette.WOOD_DARK, Palette.WOOD, 0.06, 0.5, 0.6, 0.0, 0.5, 0.0)
		"shell":
			var b := _rigid(e, _sphere(0.035), 0.06, 0.15, 0.8)
			_mesh(b, PropMeshes.shell(variant), thin)
			e.radius = 0.045
			e.props = {"rigid": 0.9, "buoyancy": 0.0, "resonance": 0.3, "sound": "tink", "mass": 0.06}
			e.look = _look(Palette.PEACH, Palette.PAPER_LIGHT, 0.045, 0.6, 0.1, 0.6, 0.0, 0.7)
		"teacup":
			var b := _rigid(e, _cyl(0.045, 0.07), 0.12, 0.1, 0.8, Vector3(0, 0.035, 0))
			_mesh(b, PropMeshes.teacup(), thin)
			e.radius = 0.05
			e.props = {"rigid": 0.9, "buoyancy": 0.6, "resonance": 0.6, "sound": "ting", "container": 0.2, "mass": 0.12}
			e.look = _look(Palette.PAPER_LIGHT, Palette.PINK, 0.05, 0.6, 0.1, 0.2, 0.0, 0.8)
		"watering_can":
			var b := _rigid(e, _box(Vector3(0.18, 0.18, 0.13)), 0.45, 0.1, 0.8, Vector3(0, 0.09, 0))
			_mesh(b, PropMeshes.watering_can(), outline)
			e.radius = 0.14
			e.props = {"rigid": 0.8, "buoyancy": 0.4, "resonance": 0.5, "sound": "tonk", "container": 1.0, "mass": 0.45}
			e.look = _look(Palette.MINT, Palette.MINT.darkened(0.1), 0.15, 0.4, 0.3, 0.2, 0.0, 0.5)
			e.state = {"water": 0.0}
		"bucket":
			var b := _rigid(e, _cyl(0.09, 0.16), 0.3, 0.1, 0.8, Vector3(0, 0.08, 0))
			_mesh(b, PropMeshes.bucket(), outline)
			e.radius = 0.1
			e.props = {"rigid": 0.7, "buoyancy": 0.6, "resonance": 0.4, "sound": "tonk", "container": 0.7, "mass": 0.3}
			e.look = _look(Palette.SKY_BLUE, Palette.INK, 0.1, 0.6, 0.2, 0.1, 0.0, 0.4)
			e.state = {"water": 0.0}
		# --- Pierres, bois ---------------------------------------------------------------------
		"stump":
			var h := 0.32 + (variant % 4) * 0.17
			var r := 0.36 + MathX.hash01(variant) * 0.08
			var b := _static(e, _cyl(r, h + 0.1), Vector3(0, (h - 0.1) * 0.5, 0))
			_mesh(b, PropMeshes.stump(variant, h, r), outline)
			e.radius = r
			e.top_height = h
			e.props = {"rigid": 0.85, "resonance": 0.2, "sound": "thock", "climbable": true, "sit_ok": true}
			e.look = _look(Palette.BARK, Palette.WOOD_LIGHT, r, 0.7, h / 0.9, 0.5, 0.0, 0.0, 1.0)
		"log":
			var b := _static(e, null)
			var cs := CollisionShape3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = 0.27
			cap.height = 2.0
			cs.shape = cap
			cs.rotation_degrees = Vector3(0, 0, 90)
			cs.position = Vector3(0, 0.22, 0)
			b.add_child(cs)
			var mi := _mesh(b, PropMeshes.log_mesh(variant, 1.9, 0.27), outline)
			mi.position = Vector3(0, 0.22, 0)
			e.radius = 0.9
			e.top_height = 0.49
			e.props = {"rigid": 0.8, "resonance": 0.15, "sound": "thock", "sit_ok": true, "climbable": true}
			e.look = _look(Palette.BARK, Palette.WOOD_LIGHT, 0.95, 0.4, 0.9, 0.2)
		"boulder":
			var radii := Vector3(0.75, 0.55 + (variant % 3) * 0.2, 0.65)
			var b := _static(e, _sphere(radii.y * 0.95), Vector3(0, radii.y * 0.55, 0))
			_mesh(b, PropMeshes.rock(variant, radii), outline)
			e.radius = radii.x
			e.top_height = radii.y * 1.55
			e.props = {"rigid": 1.0, "resonance": 0.05, "sound": "thock", "climbable": true}
			e.look = _look(Palette.ROCK, Palette.ROCK_SHADE, radii.x, 0.65, 0.1, 0.3, 0.0, 0.1)
		"flat_rock":
			var radii := Vector3(1.0, 0.22, 0.8)
			var b := _static(e, _cyl(0.85, 0.36), Vector3(0, 0.18, 0))
			_mesh(b, PropMeshes.rock(variant + 50, radii), outline)
			e.radius = 0.9
			e.top_height = 0.33
			e.props = {"rigid": 1.0, "resonance": 0.05, "sound": "thock", "sit_ok": true, "climbable": true, "warm": true}
			e.look = _look(Palette.ROCK, Palette.ROCK_SHADE, 0.95, 0.5, 0.2, 0.85, 0.0, 0.1)
		"stepping_stone":
			var b := _static(e, _cyl(0.32, 0.5), Vector3(0, 0.0, 0))
			_mesh(b, PropMeshes.stepping_stone(variant), thin)
			e.radius = 0.33
			e.top_height = 0.25
			e.props = {"rigid": 1.0, "climbable": true, "resonance": 0.05, "sound": "thock"}
			e.look = _look(Palette.ROCK, Palette.ROCK_SHADE, 0.33, 0.6, 0.1, 0.7, 0.0, 0.15)
		# --- Arbres, buissons --------------------------------------------------------------------
		"tree", "apple_tree", "cherry_tree", "big_tree":
			var leaf_a := Palette.LEAF_DARK
			var leaf_b := Palette.LEAF_LIGHT
			if kind == "cherry_tree":
				leaf_a = Palette.PINK.darkened(0.06)
				leaf_b = Palette.PINK.lightened(0.12)
			var parts: Array = PropMeshes.tree_round(variant, leaf_a, leaf_b)
			var b := _static(e, _cyl(0.26, 2.6), Vector3(0, 1.3, 0))
			_mesh(b, parts[0], outline, "Trunk")
			var crown := _mesh(b, parts[1], Mats.toon(1.0, 0.025), "Crown")
			if kind == "big_tree":
				b.scale = Vector3(1.45, 1.4, 1.45)
			e.radius = 0.3
			e.top_height = float(parts[2])
			e.props = {"rigid": 0.9, "shakeable": true, "resonance": 0.1, "sound": "rustle", "grows": true}
			var lc := leaf_a.lerp(leaf_b, 0.5)
			e.look = _look(lc, Palette.BARK, 2.2, 0.75, 0.55, 0.0, 0.55, 0.0, 1.0)
			if kind == "apple_tree":
				e.props["fruit"] = "apple"
				e.state = {"fruits": 4}
				e.look["c2"] = Palette.APPLE_RED
				_add_tree_fruits(crown, float(parts[2]))
		"pine":
			var parts: Array = PropMeshes.tree_pine(variant)
			var b := _static(e, _cyl(0.24, 2.0), Vector3(0, 1.0, 0))
			_mesh(b, parts[0], outline, "Trunk")
			_mesh(b, parts[1], Mats.toon(1.0, 0.02), "Crown")
			e.radius = 0.28
			e.top_height = float(parts[2])
			e.props = {"rigid": 0.9, "shakeable": true, "resonance": 0.1, "sound": "rustle", "drops": "pinecone"}
			e.look = _look(Palette.PINE, Palette.BARK, 2.0, 0.45, 0.8, 0.0, 0.6, 0.0, 1.0)
			e.state = {"cones": 2}
		"birch":
			var parts: Array = PropMeshes.tree_birch(variant)
			var b := _static(e, _cyl(0.16, 3.0), Vector3(0, 1.5, 0))
			_mesh(b, parts[0], outline, "Trunk")
			_mesh(b, parts[1], Mats.toon(1.0, 0.03), "Crown")
			e.radius = 0.18
			e.top_height = float(parts[2])
			e.props = {"rigid": 0.85, "shakeable": true, "resonance": 0.1, "sound": "rustle"}
			e.look = _look(Palette.LEAF_LIGHT, Color("f3eee6"), 1.8, 0.6, 0.85, 0.0, 0.5, 0.05, 1.0)
		"bush", "bush_blue", "bush_red":
			var dots := Color(0, 0, 0, 0)
			if kind == "bush_blue":
				dots = Palette.BERRY_BLUE
			elif kind == "bush_red":
				dots = Palette.BERRY_RED
			var b := _static(e, _sphere(0.45), Vector3(0, 0.35, 0))
			_mesh(b, PropMeshes.bush(variant, Palette.LEAF_DARK, Palette.LEAF, dots), Mats.toon(1.0, 0.015))
			e.radius = 0.6
			e.top_height = 0.8
			e.props = {"rigid": 0.3, "shakeable": true, "resonance": 0.15, "sound": "rustle", "grows": true}
			e.look = _look(Palette.LEAF, dots if dots.a > 0.0 else Palette.LEAF_DARK, 0.65, 0.85, 0.1, 0.2, 0.75, 0.0, 1.0)
			if kind == "bush_blue":
				e.props.merge({"edible": 0.12, "taste": 0.6, "fragrance": 0.25, "berries_max": 8})
				e.state = {"berries": 8}
			elif kind == "bush_red":
				e.props.merge({"edible": 0.08, "taste": -0.55, "fragrance": 0.15, "berries_max": 8})
				e.state = {"berries": 8}
		# --- Fleurs et champignons -------------------------------------------------------------
		"daisy", "poppy", "bluebell", "tulip", "sunflower", "lavender", "dandelion":
			var b := _static(e, null)
			_mesh(b, PropMeshes.flower(kind, variant), fine, "Flower")
			e.radius = 0.08 if kind != "sunflower" else 0.15
			e.top_height = 0.3 if kind != "sunflower" else 0.95
			var fr := {"daisy": 0.4, "poppy": 0.15, "bluebell": 0.7, "tulip": 0.5, "sunflower": 0.2, "lavender": 0.9, "dandelion": 0.1}
			e.props = {"rigid": 0.05, "fragrance": fr[kind], "grows": true, "resonance": 0.0, "edible": 0.0, "taste": -0.35}
			if kind == "dandelion":
				e.props["fragile"] = true
			e.state = {"bloom": 1.0}
			var pc := {"daisy": Palette.WHITE_PETAL, "poppy": Palette.CORAL, "bluebell": Palette.SKY_BLUE.lerp(Palette.LAVENDER, 0.4),
				"tulip": Palette.PINK, "sunflower": Palette.SUN_YELLOW, "lavender": Palette.LAVENDER, "dandelion": Color("fffdf6")}
			var cc := {"daisy": Palette.SUN_YELLOW, "poppy": Palette.INK, "bluebell": Palette.LEAF, "tulip": Palette.LEAF,
				"sunflower": Palette.WOOD_DARK, "lavender": Palette.LEAF, "dandelion": Palette.LEAF}
			var sz := 0.9 if kind == "sunflower" else 0.3
			e.look = _look(pc[kind], cc[kind], sz, 0.5 if kind != "dandelion" else 0.95, 0.65, 0.1, 0.9 if kind == "dandelion" else 0.1, 0.05, 1.0)
		"mushroom_red", "mushroom_glow", "mushroom_brown":
			var mk := kind.trim_prefix("mushroom_")
			var b := _static(e, null)
			var mat: Material = thin
			if mk == "glow":
				mat = Mats.glowing(Color("a9d3ff"), 0.0, 0.55, 0.65)
			_mesh(b, PropMeshes.mushroom(mk, variant), mat, "Mushroom")
			e.radius = 0.1
			e.top_height = 0.2
			match mk:
				"red":
					e.props = {"rigid": 0.2, "spores": true, "edible": 0.05, "taste": -0.8, "fragrance": -0.2, "grows": true}
					e.look = _look(Palette.MUSHROOM_RED, Palette.WHITE_PETAL, 0.1, 0.6, 0.2, 0.4, 0.0, 0.2, 1.0)
				"glow":
					e.props = {"rigid": 0.2, "glow_touch": true, "edible": 0.05, "taste": -0.3, "fragrance": 0.1, "grows": true}
					e.look = _look(Color("b9d4f0"), Palette.MUSHROOM_CREAM, 0.1, 0.6, 0.2, 0.4, 0.0, 0.3, 1.0, 0.25)
				"brown":
					e.props = {"rigid": 0.25, "edible": 0.15, "taste": 0.25, "fragrance": 0.2, "grows": true}
					e.look = _look(Color("d8b48f"), Palette.MUSHROOM_CREAM, 0.1, 0.6, 0.2, 0.4, 0.0, 0.1, 1.0)
		"leaf_pile":
			var b := _static(e, null)
			_mesh(b, PropMeshes.leaf_pile(variant), thin, "Leaves")
			e.radius = 0.55
			e.top_height = 0.25
			e.props = {"soft": true, "scatter": true, "resonance": 0.35, "sound": "rustle", "rigid": 0.05}
			e.look = _look(Palette.PEACH, Palette.CORAL, 0.55, 0.7, 0.1, 0.6, 0.8, 0.0, 0.0)
		# --- Mobilier ----------------------------------------------------------------------------
		"chime":
			var b := _static(e, _cyl(0.05, 1.3), Vector3(0, 0.65, 0))
			_mesh(b, PropMeshes.chime_post(), outline)
			e.radius = 0.12
			e.top_height = 1.1
			e.props = {"rigid": 0.9, "resonance": 0.95, "sound": "chime"}
			e.look = _look(Palette.SUN_YELLOW, Palette.WOOD, 0.3, 0.3, 0.85, 0.0, 0.0, 0.8, 1.0)
		"lantern":
			var b := _static(e, _cyl(0.06, 1.2), Vector3(0, 0.6, 0))
			var parts: Array = PropMeshes.lantern_post()
			_mesh(b, parts[0], outline, "Post")
			var core := _mesh(b, parts[1], Mats.glowing(Palette.BUTTER, 0.0, 0.0, 0.7), "Core")
			core.set_meta("glow_core", true)
			e.radius = 0.15
			e.top_height = 1.0
			e.props = {"rigid": 0.9, "light_toggle": true, "resonance": 0.2, "sound": "tonk"}
			e.look = _look(Palette.INK, Palette.BUTTER, 0.3, 0.3, 0.85, 0.0, 0.0, 0.5, 1.0)
			e.state = {"lit": true}
		"bed":
			var b := _static(e, _box(Vector3(0.9, 0.22, 0.6)), Vector3(0, 0.11, 0))
			_mesh(b, PropMeshes.bed(), outline)
			e.radius = 0.5
			e.top_height = 0.26
			e.props = {"rigid": 0.1, "sit_ok": true, "soft": true, "sleep_spot": true}
			e.look = _look(Palette.LILAC, Palette.PINK, 0.5, 0.5, 0.4, 0.7, 0.6, 0.0)
		"table":
			var b := _static(e, _cyl(0.32, 0.46), Vector3(0, 0.23, 0))
			_mesh(b, PropMeshes.table_round(), outline)
			e.radius = 0.34
			e.top_height = 0.45
			e.props = {"rigid": 0.8, "climbable": true, "resonance": 0.3, "sound": "tonk"}
			e.look = _look(Palette.WOOD, Palette.WOOD_DARK, 0.35, 0.6, 0.3, 0.8, 0.0, 0.1)
		"bench":
			var b := _static(e, _box(Vector3(1.3, 0.4, 0.38)), Vector3(0, 0.2, 0))
			_mesh(b, PropMeshes.bench(), outline)
			e.radius = 0.65
			e.top_height = 0.4
			e.props = {"rigid": 0.8, "sit_ok": true, "climbable": true, "resonance": 0.25, "sound": "thock"}
			e.look = _look(Palette.WOOD, Palette.WOOD_LIGHT, 0.65, 0.2, 0.8, 0.6, 0.0, 0.1)
		"swing":
			var b := _static(e, null)
			var seat := _mesh(b, PropMeshes.swing_seat(), outline, "Seat")
			seat.position = Vector3(0, 0.42, 0)
			for sx in [-0.21, 0.21]:
				var rope := _mesh(b, PropMeshes.rope(2.9), thin, "Rope")
				rope.position = Vector3(sx, 3.33, 0)
			e.radius = 0.3
			e.top_height = 0.45
			e.props = {"sit_ok": true, "springy": true, "rigid": 0.6, "resonance": 0.1, "sound": "creak"}
			e.look = _look(Palette.WOOD, Palette.WOOD_LIGHT, 0.3, 0.2, 0.7, 0.7, 0.0, 0.1)
		_:
			push_error("EntityFactory: sorte inconnue %s" % kind)
			return null
	e.node.name = kind
	return e


static func _add_tree_fruits(crown: MeshInstance3D, top: float) -> void:
	var holder := Node3D.new()
	holder.name = "Fruits"
	crown.add_child(holder)
	for i in 4:
		var a := TAU * i / 4.0 + 0.4
		var mi := MeshInstance3D.new()
		mi.mesh = PropMeshes.apple()
		mi.material_override = Mats.toon(0.65)
		mi.position = Vector3(cos(a) * 1.25, top - 0.7 + (i % 2) * 0.35, sin(a) * 1.2)
		holder.add_child(mi)
