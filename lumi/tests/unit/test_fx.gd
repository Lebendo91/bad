extends LumiTest
## FxLayer : création, vieillissement, disparition, tampon cohérent, coût de mise à jour.

const STRIDE := 20

var FX: GDScript


func run() -> void:
	FX = load("res://src/world/fx_layer.gd")
	var fx = FX.new()
	check(fx.active_count() == 0 and fx.multimesh.visible_instance_count == 0, "aucune particule au départ, rien de dessiné")
	check(fx.buffer.size() == FX.MAX * STRIDE and fx.multimesh.instance_count == FX.MAX, "tampon de 256 × 20 flottants")
	fx.puff(Vector3(1, 1, 1), Color("f7c9a8"), 8)
	check(fx.active_count() == 8, "8 bouffées créées")
	fx.step(1.0 / 60.0)
	check(fx.multimesh.visible_instance_count == 8, "8 instances visibles")
	check(_buffer_ok(fx), "tampon cohérent après une image")
	var s0: float = fx.buffer[0]
	for k in 6:
		fx.step(1.0 / 60.0)
	var a0: float = fx.buffer[15]
	for k in 30:
		fx.step(1.0 / 60.0)
	check(fx.buffer[0] > s0, "les bouffées gonflent en vieillissant (%.3f > %.3f)" % [fx.buffer[0], s0])
	check(fx.buffer[15] < a0 - 0.05, "elles s'effacent (alpha %.2f puis %.2f)" % [a0, fx.buffer[15]])
	for k in 120:
		fx.step(1.0 / 60.0)
	check(fx.active_count() == 0 and fx.multimesh.visible_instance_count == 0, "toutes disparues après 2,5 s")
	check(fx.buffer[0] == 0.0 and fx.buffer[15] == 0.0, "instances libérées effacées")

	# Chaque forme, puis chute des feuilles jusqu'au sol indicatif.
	fx.sparkle(Vector3.ZERO, 8)
	fx.leaves(Vector3(0, 0.0, 0), 10, 1.0)
	fx.drops(Vector3(0, 1, 0), Vector3(1, 0, 0), 10)
	fx.splash(Vector3(2, 0, 2), 1.0)
	fx.seeds(Vector3(0, 0.3, 0), 12)
	fx.step(0.02)
	var shapes := {}
	for i in fx.active_count():
		shapes[int(fx.buffer[i * STRIDE + 17])] = true
	check(shapes.size() == 6, "les six formes sont présentes (%d)" % shapes.size())
	check(_buffer_ok(fx), "tampon cohérent avec toutes les formes")
	var landed := 0
	for k in 240:
		fx.step(1.0 / 60.0)
		var n_landed := 0
		for i in fx.active_count():
			if fx.buffer[i * STRIDE + 17] == float(FX.Shape.LEAF) and fx._landed[i] == 1:
				n_landed += 1
				if absf(fx._pos[i].y - (-0.25)) > 0.001:
					n_landed = -100
		landed = maxi(landed, n_landed)
	check(landed > 3, "des feuilles se posent sur le sol indicatif (%d)" % landed)
	for k in 600:
		fx.step(1.0 / 60.0)
	check(fx.active_count() == 0, "tout a disparu en fondu")

	# Saturation : jamais plus de 256 particules.
	for k in 40:
		fx.seeds(Vector3(0, 0.5, 0), 12)
	check(fx.active_count() == FX.MAX, "plafond de 256 particules respecté")
	fx.step(0.5)
	var t0 := Time.get_ticks_usec()
	var n := 60
	for k in n:
		fx.step(1.0 / 60.0)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0 / n
	check(fx.active_count() == FX.MAX, "256 aigrettes toujours actives")
	check(ms < 2.0, "mise à jour de 256 particules en %.3f ms (< 2 ms)" % ms)
	check(_buffer_ok(fx), "tampon cohérent à 256 particules")
	fx.clear()
	check(fx.multimesh.visible_instance_count == 0, "vidage : plus rien n'est dessiné")
	fx.free()


func _buffer_ok(fx) -> bool:
	var b: PackedFloat32Array = fx.buffer
	for i in fx.active_count():
		var o: int = i * STRIDE
		var shape := b[o + 17]
		if shape < 0.0 or shape > 5.0 or shape != floorf(shape):
			return false
		if b[o + 15] < 0.0 or b[o + 15] > 1.0 or b[o] < 0.0:
			return false
		if not (is_finite(b[o + 3]) and is_finite(b[o + 7]) and is_finite(b[o + 11])):
			return false
		if b[o] != b[o + 5] or b[o] != b[o + 10] or b[o + 1] != 0.0 or b[o + 4] != 0.0:
			return false
	for i in range(fx.active_count(), FX.MAX):
		if b[i * STRIDE] != 0.0 or b[i * STRIDE + 15] != 0.0:
			return false
	return true
