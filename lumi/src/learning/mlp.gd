class_name Mlp
extends RefCounted
## Perceptron multicouche dense : couches cachées tanh, sortie linéaire, perte MSE, Adam.
##
## Rangement interne (choisi pour la vitesse en GDScript) : pour chaque couche, les poids sont
## groupés par blocs de 4 sorties dans un PackedVector4Array, élément [j4 * n_in + i] =
## poids de l'entrée i vers les sorties 4·j4 … 4·j4+3 (complété par des zéros). Un produit
## « Vector4 × réel » fait ainsi 4 multiplications-additions par instruction interprétée.
## Entrées, sorties et sérialisation restent des PackedFloat32Array (ordre ligne par ligne).
##
## Non partagé entre fils : pour entraîner en arrière-plan, travailler sur un clone().

const VERSION := 1
const FORMAT := "lumi.mlp"

## Tailles des couches, entrée comprise (ex. [32, 32, 32, 10]).
var sizes := PackedInt32Array()
var weight_decay := 1.0e-4   ## décroissance des poids découplée (AdamW), pas sur les biais
var beta1 := 0.9
var beta2 := 0.999
var epsilon := 1.0e-8
var grad_clip := 5.0         ## norme maximale du gradient d'un lot (0 = sans limite)
var steps := 0               ## pas d'Adam effectués
var seed := 0

var _w: Array[PackedVector4Array] = []
var _b: Array[PackedVector4Array] = []
var _mw: Array[PackedVector4Array] = []
var _vw: Array[PackedVector4Array] = []
var _mb: Array[PackedVector4Array] = []
var _vb: Array[PackedVector4Array] = []
var _gw: Array[PackedVector4Array] = []
var _gb: Array[PackedVector4Array] = []


## layer_sizes vide : réseau vide (utilisé par from_dict).
func _init(layer_sizes: Array = [], rng_seed: int = 0) -> void:
	if layer_sizes.size() >= 2:
		for s in layer_sizes:
			sizes.append(int(s))
		seed = rng_seed
		_allocate()
		_xavier_init()


func input_size() -> int:
	return sizes[0] if sizes.size() > 0 else 0


func output_size() -> int:
	return sizes[sizes.size() - 1] if sizes.size() > 0 else 0


func layer_count() -> int:
	return maxi(sizes.size() - 1, 0)


func param_count() -> int:
	var n := 0
	for l in layer_count():
		n += sizes[l] * sizes[l + 1] + sizes[l + 1]
	return n


# --- Calcul ----------------------------------------------------------------------------------

## Propagation avant. x est complété par des zéros (ou tronqué) à la taille d'entrée.
func forward(x: PackedFloat32Array) -> PackedFloat32Array:
	var a := _fit_input(x)
	var nl := layer_count()
	for l in nl:
		a = _layer_forward(l, a, l < nl - 1)
	return a


## Un pas d'Adam sur un lot (MSE). xs, ys : tableaux de PackedFloat32Array.
## Renvoie l'erreur quadratique moyenne du lot AVANT la mise à jour.
func train_batch(xs: Array, ys: Array, lr: float) -> float:
	if mini(xs.size(), ys.size()) == 0 or layer_count() == 0:
		return 0.0
	var loss := _accumulate(xs, ys)
	_adam_step(lr)
	return loss


## Gradient de la MSE du lot par rapport aux paramètres (ordre de get_params), sans mise à
## jour : sert aux vérifications par différences finies.
func gradient(xs: Array, ys: Array) -> PackedFloat32Array:
	_accumulate(xs, ys)
	var g := _flatten(_gw, _gb)
	for l in layer_count():
		_gw[l].fill(Vector4.ZERO)
		_gb[l].fill(Vector4.ZERO)
	return g


## Propagation avant + rétropropagation : ajoute le gradient du lot aux accumulateurs.
func _accumulate(xs: Array, ys: Array) -> float:
	var n := mini(xs.size(), ys.size())
	var nl := layer_count()
	if n == 0 or nl == 0:
		return 0.0
	var nout := output_size()
	var nout4 := (nout + 3) >> 2
	var scale := 2.0 / float(n * nout)
	var total := 0.0
	var acts: Array[PackedFloat32Array] = []
	acts.resize(nl + 1)
	for s in n:
		acts[0] = _fit_input(xs[s])
		for l in nl:
			acts[l + 1] = _layer_forward(l, acts[l], l < nl - 1)
		var out := acts[nl]
		var y: PackedFloat32Array = ys[s]
		var d := PackedVector4Array()
		d.resize(nout4)
		for j4 in nout4:
			var v := Vector4.ZERO
			for c in 4:
				var j := j4 * 4 + c
				if j < nout:
					var e := out[j] - (y[j] if j < y.size() else 0.0)
					total += e * e
					v[c] = e * scale
			d[j4] = v
		for l in range(nl - 1, -1, -1):
			d = _layer_backward(l, acts[l], d, l > 0)
	return total / float(n * nout)


## Erreur quadratique moyenne sur un ensemble (sans apprentissage).
func mse(xs: Array, ys: Array) -> float:
	var n := mini(xs.size(), ys.size())
	if n == 0:
		return 0.0
	var total := 0.0
	var count := 0
	for s in n:
		var p := forward(xs[s])
		var y: PackedFloat32Array = ys[s]
		for j in p.size():
			var e := p[j] - (y[j] if j < y.size() else 0.0)
			total += e * e
			count += 1
	return total / float(maxi(count, 1))


func _fit_input(x: PackedFloat32Array) -> PackedFloat32Array:
	var nin := sizes[0]
	if x.size() == nin:
		return x
	var c := x.duplicate()
	c.resize(nin)   # complète par des zéros ou tronque
	return c


func _layer_forward(l: int, x: PackedFloat32Array, hidden: bool) -> PackedFloat32Array:
	var nin := sizes[l]
	var nout := sizes[l + 1]
	var nout4 := (nout + 3) >> 2
	var W := _w[l]
	var B := _b[l]
	var out := PackedFloat32Array()
	out.resize(nout4 * 4)
	for j4 in nout4:
		var acc := B[j4]
		var o := j4 * nin
		for i in nin:
			acc += W[o + i] * x[i]
		if hidden:
			acc = Vector4(tanh(acc.x), tanh(acc.y), tanh(acc.z), tanh(acc.w))
		var k := j4 * 4
		out[k] = acc.x
		out[k + 1] = acc.y
		out[k + 2] = acc.z
		out[k + 3] = acc.w
	out.resize(nout)
	return out


## Accumule les gradients de la couche l et renvoie le delta de la couche précédente
## (déjà multiplié par la dérivée de tanh), en blocs de 4.
func _layer_backward(l: int, x: PackedFloat32Array, d: PackedVector4Array, need_prev: bool) -> PackedVector4Array:
	var nin := sizes[l]
	var nout4 := d.size()
	var GW := _gw[l]
	var GB := _gb[l]
	for j4 in nout4:
		var dj := d[j4]
		GB[j4] += dj
		var o := j4 * nin
		for i in nin:
			GW[o + i] += dj * x[i]
	var prev := PackedVector4Array()
	if not need_prev:
		return prev
	var W := _w[l]
	var nin4 := (nin + 3) >> 2
	prev.resize(nin4)
	var v := Vector4.ZERO
	for i in nin:
		var s := 0.0
		var o := i
		for j4 in nout4:
			s += W[o].dot(d[j4])
			o += nin
		var xi := x[i]
		v[i & 3] = s * (1.0 - xi * xi)
		if (i & 3) == 3 or i == nin - 1:
			prev[i >> 2] = v
			v = Vector4.ZERO
	return prev


func _adam_step(lr: float) -> void:
	steps += 1
	var clip_scale := 1.0
	if grad_clip > 0.0:
		var sq := 0.0
		for l in layer_count():
			for g in _gw[l]:
				sq += g.length_squared()
			for g in _gb[l]:
				sq += g.length_squared()
		var norm := sqrt(sq)
		if norm > grad_clip:
			clip_scale = grad_clip / norm
	var bc1 := 1.0 - pow(beta1, steps)
	var bc2 := 1.0 - pow(beta2, steps)
	var step_size := lr * sqrt(bc2) / bc1
	var eps_hat := epsilon * sqrt(bc2)
	var decay := 1.0 - lr * weight_decay
	for l in layer_count():
		_adam_update(_w[l], _gw[l], _mw[l], _vw[l], step_size, eps_hat, decay, clip_scale)
		_adam_update(_b[l], _gb[l], _mb[l], _vb[l], step_size, eps_hat, 1.0, clip_scale)


func _adam_update(P: PackedVector4Array, G: PackedVector4Array, M: PackedVector4Array, V: PackedVector4Array,
		step_size: float, eps_hat: float, decay: float, clip_scale: float) -> void:
	var b1 := beta1
	var b2 := beta2
	var c1 := 1.0 - b1
	var c2 := 1.0 - b2
	var e4 := Vector4(eps_hat, eps_hat, eps_hat, eps_hat)
	for k in P.size():
		var g := G[k] * clip_scale
		var m := M[k] * b1 + g * c1
		var v := V[k] * b2 + (g * g) * c2
		M[k] = m
		V[k] = v
		var den := Vector4(sqrt(v.x), sqrt(v.y), sqrt(v.z), sqrt(v.w)) + e4
		P[k] = P[k] * decay - (m / den) * step_size
		G[k] = Vector4.ZERO


# --- Construction ----------------------------------------------------------------------------

func _allocate() -> void:
	_w.clear(); _b.clear(); _mw.clear(); _vw.clear(); _mb.clear(); _vb.clear(); _gw.clear(); _gb.clear()
	for l in layer_count():
		var nw := ((sizes[l + 1] + 3) >> 2) * sizes[l]
		var nb := (sizes[l + 1] + 3) >> 2
		for arr in [_w, _mw, _vw, _gw]:
			var a := PackedVector4Array()
			a.resize(nw)
			a.fill(Vector4.ZERO)
			arr.append(a)
		for arr in [_b, _mb, _vb, _gb]:
			var a := PackedVector4Array()
			a.resize(nb)
			a.fill(Vector4.ZERO)
			arr.append(a)


## Initialisation de Xavier (Glorot uniforme), déterministe pour une graine donnée.
func _xavier_init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for l in layer_count():
		var nin := sizes[l]
		var nout := sizes[l + 1]
		var limit := sqrt(6.0 / float(nin + nout))
		var W := _w[l]
		for j in nout:
			for i in nin:
				var idx := (j >> 2) * nin + i
				var v := W[idx]
				v[j & 3] = rng.randf_range(-limit, limit)
				W[idx] = v


## Copie indépendante (paramètres et état d'Adam).
func clone() -> Mlp:
	var m := Mlp.new()
	m.sizes = sizes.duplicate()
	m.weight_decay = weight_decay
	m.beta1 = beta1
	m.beta2 = beta2
	m.epsilon = epsilon
	m.grad_clip = grad_clip
	m.steps = steps
	m.seed = seed
	for l in layer_count():
		m._w.append(_w[l].duplicate())
		m._b.append(_b[l].duplicate())
		m._mw.append(_mw[l].duplicate())
		m._vw.append(_vw[l].duplicate())
		m._mb.append(_mb[l].duplicate())
		m._vb.append(_vb[l].duplicate())
		m._gw.append(_gw[l].duplicate())
		m._gb.append(_gb[l].duplicate())
	return m


# --- Paramètres à plat (ordre canonique : par couche, W[j][i] ligne par ligne puis b[j]) -----

func get_params() -> PackedFloat32Array:
	return _flatten(_w, _b)


func set_params(p: PackedFloat32Array) -> bool:
	if p.size() != param_count():
		return false
	_unflatten(p, _w, _b)
	return true


func _flatten(ws: Array[PackedVector4Array], bs: Array[PackedVector4Array]) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(param_count())
	var k := 0
	for l in layer_count():
		var nin := sizes[l]
		var W := ws[l]
		var B := bs[l]
		for j in sizes[l + 1]:
			for i in nin:
				out[k] = W[(j >> 2) * nin + i][j & 3]
				k += 1
		for j in sizes[l + 1]:
			out[k] = B[j >> 2][j & 3]
			k += 1
	return out


func _unflatten(p: PackedFloat32Array, ws: Array[PackedVector4Array], bs: Array[PackedVector4Array]) -> void:
	var k := 0
	for l in layer_count():
		var nin := sizes[l]
		var W := ws[l]
		var B := bs[l]
		for j in sizes[l + 1]:
			for i in nin:
				var idx := (j >> 2) * nin + i
				var v := W[idx]
				v[j & 3] = p[k]
				W[idx] = v
				k += 1
		for j in sizes[l + 1]:
			var vb := B[j >> 2]
			vb[j & 3] = p[k]
			B[j >> 2] = vb
			k += 1


# --- Sérialisation (JSON) ---------------------------------------------------------------------

## include_optimizer : sauvegarde aussi les moments d'Adam (reprise exacte de l'entraînement).
func to_dict(include_optimizer := true) -> Dictionary:
	var d := {
		"format": FORMAT, "version": VERSION, "sizes": Array(sizes), "seed": str(seed),
		"steps": steps, "weight_decay": weight_decay, "beta1": beta1, "beta2": beta2,
		"epsilon": epsilon, "grad_clip": grad_clip,
		"params": Mlp.encode_floats(get_params()),
	}
	if include_optimizer:
		d["adam_m"] = Mlp.encode_floats(_flatten(_mw, _mb))
		d["adam_v"] = Mlp.encode_floats(_flatten(_vw, _vb))
	return d


## Renvoie null si le dictionnaire est invalide ou d'une version inconnue.
static func from_dict(d: Dictionary) -> Mlp:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return null
	var sz: Array = d.get("sizes", [])
	if sz.size() < 2:
		return null
	var m := Mlp.new()
	for s in sz:
		m.sizes.append(int(s))
	m.seed = str(d.get("seed", "0")).to_int()
	m.steps = int(d.get("steps", 0))
	m.weight_decay = float(d.get("weight_decay", m.weight_decay))
	m.beta1 = float(d.get("beta1", m.beta1))
	m.beta2 = float(d.get("beta2", m.beta2))
	m.epsilon = float(d.get("epsilon", m.epsilon))
	m.grad_clip = float(d.get("grad_clip", m.grad_clip))
	m._allocate()
	if not m.set_params(Mlp.decode_floats(d.get("params", ""))):
		return null
	if d.has("adam_m") and d.has("adam_v"):
		var pm := Mlp.decode_floats(d["adam_m"])
		var pv := Mlp.decode_floats(d["adam_v"])
		if pm.size() == m.param_count() and pv.size() == m.param_count():
			m._unflatten(pm, m._mw, m._mb)
			m._unflatten(pv, m._vw, m._vb)
	else:
		m.steps = 0   # moments perdus : on repart d'un Adam neuf
	return m


## Réels 32 bits -> texte base64 (exact et compact, compatible JSON).
static func encode_floats(a: PackedFloat32Array) -> String:
	return "" if a.is_empty() else Marshalls.raw_to_base64(a.to_byte_array())


static func decode_floats(v: Variant) -> PackedFloat32Array:
	if v is String:
		return PackedFloat32Array() if v == "" else Marshalls.base64_to_raw(v).to_float32_array()
	if v is Array or v is PackedFloat32Array or v is PackedFloat64Array:
		return PackedFloat32Array(v)
	return PackedFloat32Array()
