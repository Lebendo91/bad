class_name WorldEntity
extends RefCounted
## Un objet du monde : corps physique + propriétés cachées + apparence perceptible + état.
##
## `kind` et `props` sont la vérité du monde : l'esprit de Lumi n'y accède jamais directement.
## Il ne reçoit que l'apparence (`look`), bruitée par la perception, et les effets observables
## de ses gestes calculés par WorldRules.

var key: String
var kind: String
var variant := 0           ## variante de forme (aspect seulement)
var node: Node3D
var props := {}
var look := {}
var state := {}
var movable := false
var radius := 0.2          ## rayon horizontal approximatif (m)
var top_height := 0.0      ## hauteur du dessus (objets sur lesquels on peut monter/s'asseoir)
var present := true        ## faux si l'objet a disparu (mangé, coulé, cueilli...)
var spawned := false       ## créé pendant la vie (pomme tombée...) et non par la génération
var home_position := Vector3.ZERO


func position() -> Vector3:
	if node and is_instance_valid(node):
		return node.global_position
	return home_position


func prop(name: String, default: Variant = 0.0) -> Variant:
	return props.get(name, default)


func is_anchored() -> bool:
	return not movable


## Point le plus haut de l'objet (pour la perception et le saut).
func top_point() -> Vector3:
	return position() + Vector3(0, top_height, 0)


func to_save() -> Dictionary:
	var p := position()
	var d := {"present": present, "state": state, "pos": [p.x, p.y, p.z]}
	if node is RigidBody3D:
		var rb := node as RigidBody3D
		var b := rb.global_basis.get_rotation_quaternion()
		d["rot"] = [b.x, b.y, b.z, b.w]
	if spawned:
		d["kind"] = kind
		d["spawned"] = true
		d["variant"] = variant
		d["home"] = [home_position.x, home_position.y, home_position.z]
	return d
