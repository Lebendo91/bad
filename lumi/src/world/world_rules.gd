class_name WorldRules
extends RefCounted
## Règles physiques du monde : effet d'un verbe appliqué à un objet.
##
## Aucune règle n'est écrite pour un objet particulier : l'effet dépend des propriétés
## (masse, rigidité, flottabilité, parfum, résonance, ancrage...). Le résultat est un vecteur
## d'effets observables (10 dimensions) que l'esprit de Lumi apprend à prédire.

enum Fx { MOVED, SOUND, LIGHT, SMELL, TASTE, NUTRITION, HARDNESS, TRANSFORMED, WET, ACHIEVED }
const FX_COUNT := 10
const FX_NAMES := ["déplacement", "son", "lumière", "odeur", "goût", "nourriture", "dureté", "transformation", "mouillé", "réussite"]

## Verbes moteurs disponibles. Les préconditions (proximité, mains libres...) relèvent du corps.
const VERBS := ["look", "sniff", "touch", "push", "pick_up", "drop", "throw", "eat", "shake", "sit_on", "jump_into", "fill", "pour"]
const VERB_FR := {
	"look": "regarder", "sniff": "renifler", "touch": "toucher", "push": "pousser", "pick_up": "prendre",
	"drop": "poser", "throw": "lancer", "eat": "goûter", "shake": "secouer", "sit_on": "m'asseoir sur",
	"jump_into": "sauter dans", "fill": "remplir", "pour": "verser de l'eau sur",
}
const MAX_CARRY_MASS := 0.6
const MAX_CARRY_RADIUS := 0.2

var world: Node   ## World
var rng := RandomNumberGenerator.new()


func _init(w: Node) -> void:
	world = w
	rng.seed = 424242


func _noise(sd := 0.03) -> float:
	return MathX.gauss(rng, 0.0, sd)


func _out() -> Dictionary:
	var v := PackedFloat32Array()
	v.resize(FX_COUNT)
	v.fill(0.0)
	return {"v": v, "events": [], "spawned": [], "fail": ""}


static func clamp_fx(v: PackedFloat32Array) -> PackedFloat32Array:
	for i in v.size():
		var lo := -1.0 if i in [Fx.LIGHT, Fx.SMELL, Fx.TASTE] else 0.0
		v[i] = clampf(v[i], lo, 1.0)
	return v


## Applique un verbe. Coroutine : certains effets s'observent pendant ~1 s (chute, roulement).
func act(verb: String, actor: Node3D, target: WorldEntity, params := {}) -> Dictionary:
	var o := _out()
	var v: PackedFloat32Array = o["v"]
	if target != null and not target.present:
		o["fail"] = "absent"
		return o
	match verb:
		"look":
			v[Fx.ACHIEVED] = 1.0
		"sniff":
			var fr := float(target.prop("fragrance", 0.0))
			if target.kind in ["daisy", "poppy", "bluebell", "tulip", "sunflower", "lavender"]:
				fr *= clampf(float(target.state.get("bloom", 1.0)), 0.2, 1.3)
			v[Fx.SMELL] = fr + _noise(0.04)
			v[Fx.ACHIEVED] = 1.0
			if absf(fr) > 0.05:
				o["events"].append("smell")
		"touch":
			await _touch(actor, target, o)
		"push":
			await _push(actor, target, o, float(params.get("force", 1.0)))
		"pick_up":
			await _pick_up(actor, target, o)
		"drop":
			await _release(actor, o, Vector3.ZERO)
		"throw":
			var dir: Vector3 = params.get("dir", -actor.global_basis.z)
			var f := float(params.get("force", 1.0))
			await _release(actor, o, (MathX.flat(dir).normalized() * 2.2 + Vector3.UP * 1.6) * f)
		"eat":
			await _eat(actor, target, o)
		"shake":
			await _shake(actor, target, o, 1.0)
		"sit_on":
			_sit(actor, target, o)
		"jump_into":
			_jump_into(actor, target, o)
		"fill":
			_fill(actor, o)
		"pour":
			_pour(actor, target, o)
		_:
			o["fail"] = "verbe inconnu"
	clamp_fx(v)
	return o


# --- Implémentations -------------------------------------------------------------------------

## Un être vivant farouche (grenouille, papillon...) s'enfuit dès qu'on s'en approche trop.
static func is_skittish(e: WorldEntity) -> bool:
	return bool(e.prop("alive", false)) and bool(e.prop("skittish", false))


func _flee(actor: Node3D, e: WorldEntity, o: Dictionary) -> void:
	var v: PackedFloat32Array = o["v"]
	await world.frog_flee(e, actor.global_position)
	v[Fx.MOVED] = 1.0
	v[Fx.SOUND] = 0.4
	v[Fx.ACHIEVED] = 0.0
	o["events"].append("fled")


func _touch(actor: Node3D, e: WorldEntity, o: Dictionary) -> void:
	var v: PackedFloat32Array = o["v"]
	if is_skittish(e):
		await _flee(actor, e, o)
		return
	v[Fx.HARDNESS] = float(e.prop("rigid", 0.5)) + _noise()
	v[Fx.ACHIEVED] = 1.0
	var res := float(e.prop("resonance", 0.0))
	if res > 0.05:
		v[Fx.SOUND] = res * (0.85 + rng.randf() * 0.15)
		world.play_sound(str(e.prop("sound", "tap")), e.position(), v[Fx.SOUND])
		o["events"].append("sound")
	if e.prop("light_toggle", false):
		var lit := not bool(e.state.get("lit", false))
		e.state["lit"] = lit
		world.set_lantern_lit(e, lit)
		v[Fx.LIGHT] = 1.0 if lit else -1.0
		v[Fx.TRANSFORMED] = 1.0
		o["events"].append("light_on" if lit else "light_off")
	if e.prop("spores", false):
		world.puff(e.position() + Vector3(0, 0.15, 0), Color("f6e7c8"))
		v[Fx.SMELL] = -0.3 + _noise()
		v[Fx.TRANSFORMED] = 1.0
		o["events"].append("spores")
	if e.prop("glow_touch", false):
		e.state["glow_until"] = SimClock.world_time + 1200.0
		world.refresh_entity_visual(e)
		v[Fx.LIGHT] = 0.7
		v[Fx.TRANSFORMED] = 1.0
		o["events"].append("glow")
	if e.prop("fragile", false) and float(e.state.get("bloom", 1.0)) > 0.5:
		e.state["bloom"] = 0.0
		e.state["regrow_at"] = SimClock.world_time + 86400.0
		world.puff(e.position() + Vector3(0, 0.32, 0), Color("fffdf6"), 14)
		world.refresh_entity_visual(e)
		v[Fx.TRANSFORMED] = 1.0
		o["events"].append("dispersed")
	if e.movable and not bool(e.state.get("held", false)):
		# Une petite tape fait bouger un peu les objets légers.
		var rb := e.node as RigidBody3D
		if rb and float(e.prop("mass", 1.0)) < 0.4:
			var before := rb.global_position
			var dir := MathX.flat(rb.global_position - actor.global_position).normalized()
			rb.apply_central_impulse(dir * 0.08 + Vector3.UP * 0.02)
			await world.get_tree().create_timer(0.6, false, true).timeout
			v[Fx.MOVED] = clampf(rb.global_position.distance_to(before) / 2.0, 0.0, 1.0)


func _push(actor: Node3D, e: WorldEntity, o: Dictionary, force: float) -> void:
	var v: PackedFloat32Array = o["v"]
	if is_skittish(e):
		await _flee(actor, e, o)
		return
	v[Fx.HARDNESS] = float(e.prop("rigid", 0.5)) + _noise()
	var dir := MathX.flat(e.position() - actor.global_position).normalized()
	if e.movable:
		var rb := e.node as RigidBody3D
		var before := rb.global_position
		var mass := maxf(rb.mass, 0.02)
		# Impulsion bornée : Lumi est petit (~2 N·s au maximum).
		var impulse := clampf(force, 0.2, 1.6) * 0.95
		rb.sleeping = false
		rb.apply_central_impulse(dir * impulse + Vector3.UP * impulse * 0.12)
		var res := float(e.prop("resonance", 0.0))
		if res > 0.05:
			v[Fx.SOUND] = res * clampf(impulse / mass * 0.25, 0.2, 1.0)
			world.play_sound(str(e.prop("sound", "tap")), e.position(), v[Fx.SOUND])
		var splashed := [false]
		var cb := func(key: String) -> void:
			if key == e.key:
				splashed[0] = true
		world.entity_splashed.connect(cb)
		await world.get_tree().create_timer(1.3, false, true).timeout
		world.entity_splashed.disconnect(cb)
		var moved := rb.global_position.distance_to(before)
		v[Fx.MOVED] = clampf(moved / 2.0, 0.0, 1.0)
		v[Fx.ACHIEVED] = 1.0 if moved > 0.15 else 0.0
		if splashed[0]:
			v[Fx.TRANSFORMED] = 1.0
			v[Fx.SOUND] = maxf(v[Fx.SOUND], 0.5)
			o["events"].append("splash")
		if moved > 0.15:
			o["events"].append("moved")
	else:
		v[Fx.ACHIEVED] = 0.0
		o["fail"] = "immobile"
		if e.prop("shakeable", false):
			await _shake(actor, e, o, 0.35)
			v[Fx.ACHIEVED] = 0.0


func _shake(actor: Node3D, e: WorldEntity, o: Dictionary, strength: float) -> void:
	var v: PackedFloat32Array = o["v"]
	v[Fx.HARDNESS] = maxf(v[Fx.HARDNESS], float(e.prop("rigid", 0.5)) + _noise())
	if not e.prop("shakeable", false):
		v[Fx.ACHIEVED] = 0.0
		o["fail"] = "rien ne bouge"
		return
	v[Fx.ACHIEVED] = 1.0
	v[Fx.SOUND] = maxf(v[Fx.SOUND], 0.45 * strength + _noise())
	world.play_sound("rustle", e.position() + Vector3(0, 1.5, 0), 0.5 * strength)
	world.shake_visual(e, strength)
	o["events"].append("rustle")
	var fruit := str(e.prop("fruit", ""))
	if fruit != "" and int(e.state.get("fruits", 0)) > 0 and rng.randf() < 0.75 * strength:
		e.state["fruits"] = int(e.state["fruits"]) - 1
		var a := rng.randf() * TAU
		var p := e.position() + Vector3(cos(a) * 1.1, e.top_height - 0.8, sin(a) * 1.1)
		var spawned: WorldEntity = world.spawn_entity(fruit, p)
		world.refresh_entity_visual(e)
		o["spawned"].append(spawned.key)
		o["events"].append("fruit_fell")
		v[Fx.TRANSFORMED] = 1.0
		await world.get_tree().create_timer(0.9, false, true).timeout
		world.play_sound("thud", spawned.position(), 0.5)
		v[Fx.SOUND] = maxf(v[Fx.SOUND], 0.5)
	elif str(e.prop("drops", "")) != "" and int(e.state.get("cones", 0)) > 0 and rng.randf() < 0.5 * strength:
		e.state["cones"] = int(e.state["cones"]) - 1
		var a2 := rng.randf() * TAU
		var p2 := e.position() + Vector3(cos(a2) * 0.9, 2.0, sin(a2) * 0.9)
		var sp2: WorldEntity = world.spawn_entity(str(e.prop("drops")), p2)
		o["spawned"].append(sp2.key)
		o["events"].append("cone_fell")
		v[Fx.TRANSFORMED] = 1.0
		await world.get_tree().create_timer(0.8, false, true).timeout


func _pick_up(actor: Node3D, e: WorldEntity, o: Dictionary) -> void:
	var v: PackedFloat32Array = o["v"]
	if actor.get("held") != null:
		o["fail"] = "mains prises"
		return
	if is_skittish(e):
		await _flee(actor, e, o)
		o["fail"] = "s'est enfui"
		return
	v[Fx.HARDNESS] = float(e.prop("rigid", 0.5)) + _noise()
	if not e.movable:
		o["fail"] = "enraciné" if float(e.look.get("rooted", 0.0)) > 0.5 else "trop lourd"
		return
	if float(e.prop("mass", 1.0)) > MAX_CARRY_MASS or e.radius > MAX_CARRY_RADIUS:
		o["fail"] = "trop lourd"
		return
	actor.call("hold", e)
	v[Fx.ACHIEVED] = 1.0
	o["events"].append("held")


func _release(actor: Node3D, o: Dictionary, velocity: Vector3) -> void:
	var v: PackedFloat32Array = o["v"]
	var e: WorldEntity = actor.get("held")
	if e == null:
		o["fail"] = "rien en main"
		return
	var before := e.position()
	var splashed := [false]
	var cb := func(key: String) -> void:
		if key == e.key:
			splashed[0] = true
	world.entity_splashed.connect(cb)
	actor.call("release_held", velocity)
	v[Fx.ACHIEVED] = 1.0
	await world.get_tree().create_timer(1.2, false, true).timeout
	world.entity_splashed.disconnect(cb)
	v[Fx.MOVED] = clampf(e.position().distance_to(before) / 2.0, 0.0, 1.0)
	if splashed[0]:
		v[Fx.SOUND] = 0.55
		v[Fx.TRANSFORMED] = 1.0
		o["events"].append("splash")
		if float(e.prop("buoyancy", 0.0)) < 0.5:
			o["events"].append("sank")
		else:
			o["events"].append("floats")
	else:
		var res := float(e.prop("resonance", 0.0))
		v[Fx.SOUND] = res * clampf(velocity.length() / 3.0 + 0.3, 0.2, 1.0)
		if v[Fx.SOUND] > 0.05:
			world.play_sound(str(e.prop("sound", "tap")), e.position(), v[Fx.SOUND])
	o["target_key"] = e.key


func _eat(actor: Node3D, e: WorldEntity, o: Dictionary) -> void:
	var v: PackedFloat32Array = o["v"]
	if bool(e.prop("alive", false)):
		# On ne mange jamais un être vivant : il s'enfuit.
		await _flee(actor, e, o)
		o["fail"] = "vivant"
		return
	var rigid := float(e.prop("rigid", 0.5))
	v[Fx.HARDNESS] = rigid + _noise()
	if rigid > 0.85:
		v[Fx.TASTE] = -0.3 + _noise()
		o["fail"] = "trop dur"
		o["events"].append("ouch")
		return
	var edible := float(e.prop("edible", 0.0))
	var taste := float(e.prop("taste", -0.4))
	if edible <= 0.0:
		v[Fx.TASTE] = taste + _noise(0.05)
		o["fail"] = "pas comestible"
		o["events"].append("yuck")
		return
	if e.state.has("berries"):
		if int(e.state["berries"]) <= 0:
			o["fail"] = "plus rien"
			return
		e.state["berries"] = int(e.state["berries"]) - 1
		world.refresh_entity_visual(e)
	else:
		world.consume_entity(e)
	v[Fx.NUTRITION] = edible + _noise(0.02)
	v[Fx.TASTE] = taste + _noise(0.05)
	v[Fx.SMELL] = float(e.prop("fragrance", 0.0)) * 0.5
	v[Fx.ACHIEVED] = 1.0
	v[Fx.TRANSFORMED] = 1.0
	o["events"].append("ate")
	world.play_sound("munch", actor.global_position + Vector3(0, 0.4, 0), 0.35)


func _sit(actor: Node3D, e: WorldEntity, o: Dictionary) -> void:
	var v: PackedFloat32Array = o["v"]
	v[Fx.HARDNESS] = float(e.prop("rigid", 0.5)) + _noise()
	if not e.prop("sit_ok", false):
		o["fail"] = "pas de place"
		return
	if e.top_height > 0.55 and not e.prop("springy", false):
		o["fail"] = "trop haut"
		return
	v[Fx.ACHIEVED] = 1.0
	if e.prop("springy", false):
		v[Fx.MOVED] = 0.6
		v[Fx.TRANSFORMED] = 1.0
		o["events"].append("swing")
		world.play_sound("creak", e.position() + Vector3(0, 1.0, 0), 0.25)
	o["events"].append("sit")


func _jump_into(actor: Node3D, e: WorldEntity, o: Dictionary) -> void:
	var v: PackedFloat32Array = o["v"]
	if e.prop("scatter", false):
		if float(e.state.get("scattered_until", 0.0)) > SimClock.world_time:
			v[Fx.HARDNESS] = 0.2
			v[Fx.SOUND] = 0.15
			v[Fx.ACHIEVED] = 1.0
			return
		e.state["scattered_until"] = SimClock.world_time + 1200.0
		world.scatter_leaves(e)
		v[Fx.SOUND] = 0.55 + _noise()
		v[Fx.TRANSFORMED] = 1.0
		v[Fx.HARDNESS] = 0.05
		v[Fx.ACHIEVED] = 1.0
		o["events"].append("scatter")
		return
	v[Fx.HARDNESS] = float(e.prop("rigid", 0.5)) + _noise()
	if float(e.prop("rigid", 0.5)) > 0.6:
		o["events"].append("ouch")
	o["fail"] = "dur"


func _fill(actor: Node3D, o: Dictionary) -> void:
	var v: PackedFloat32Array = o["v"]
	var e: WorldEntity = actor.get("held")
	if e == null or float(e.prop("container", 0.0)) <= 0.0:
		o["fail"] = "pas de récipient"
		return
	var p := actor.global_position
	if not world.near_water(p, 1.4):
		o["fail"] = "pas d'eau"
		return
	e.state["water"] = float(e.prop("container"))
	v[Fx.ACHIEVED] = 1.0
	v[Fx.TRANSFORMED] = 1.0
	v[Fx.SOUND] = 0.3
	v[Fx.WET] = 0.1
	o["events"].append("filled")
	world.play_sound("splash_small", p, 0.3)


func _pour(actor: Node3D, target: WorldEntity, o: Dictionary) -> void:
	var v: PackedFloat32Array = o["v"]
	var e: WorldEntity = actor.get("held")
	if e == null or float(e.state.get("water", 0.0)) <= 0.0:
		o["fail"] = "récipient vide"
		return
	e.state["water"] = 0.0
	v[Fx.ACHIEVED] = 1.0
	v[Fx.SOUND] = 0.25
	world.pour_visual(actor, target)
	world.play_sound("pour", actor.global_position + Vector3(0, 0.3, 0), 0.3)
	if target != null and target.prop("grows", false):
		target.state["watered_at"] = SimClock.world_time
		target.state["bloom"] = minf(1.3, float(target.state.get("bloom", 1.0)) + 0.3)
		# Pic de floraison mémorisé : World.update_world le fait redescendre vers 1 en un jour.
		target.state["bloom_peak"] = target.state["bloom"]
		if target.state.has("berries"):
			target.state["berries"] = mini(int(target.prop("berries_max", 8)), int(target.state["berries"]) + 2)
		world.refresh_entity_visual(target)
		world.sparkle(target.position() + Vector3(0, target.top_height * 0.7 + 0.1, 0))
		v[Fx.TRANSFORMED] = 1.0
		o["events"].append("bloomed")
	elif target != null:
		v[Fx.WET] = 0.0
		o["events"].append("wet_thing")
