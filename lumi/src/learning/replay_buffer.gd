class_name ReplayBuffer
extends RefCounted
## Tampon de rejeu : anneau des expériences récentes + réservoir de souvenirs anciens.
##
## Chaque exemple (x, y, étiquette entière) entre dans l'anneau. Quand l'anneau est plein,
## l'exemple le plus ancien en sort et est proposé au réservoir (échantillonnage de Vitter,
## algorithme R) : le réservoir garde un échantillon uniforme de tout le passé sorti de
## l'anneau, ce qui limite l'oubli catastrophique. L'échantillonnage d'un lot est uniforme
## sur l'union anneau + réservoir (indices 0..size()-1).
##
## Stockage à plat (PackedFloat32Array) ; non partagé entre fils : snapshot() en donne une
## copie indépendante pour un entraînement en arrière-plan.

const VERSION := 1
const FORMAT := "lumi.replay"

var x_dim := 0
var y_dim := 0
var ring_capacity := 512
var reservoir_capacity := 512
var added := 0          ## nombre total d'exemples ajoutés
var evicted := 0        ## nombre d'exemples sortis de l'anneau (proposés au réservoir)

var _ring_x := PackedFloat32Array()
var _ring_y := PackedFloat32Array()
var _ring_tag := PackedInt32Array()
var _ring_count := 0
var _ring_head := 0     ## prochaine case d'écriture de l'anneau
var _res_x := PackedFloat32Array()
var _res_y := PackedFloat32Array()
var _res_tag := PackedInt32Array()
var _res_count := 0
var _rng := RandomNumberGenerator.new()


func _init(p_x_dim := 0, p_y_dim := 0, p_ring := 512, p_reservoir := 512, p_seed := 1) -> void:
	x_dim = p_x_dim
	y_dim = p_y_dim
	ring_capacity = maxi(p_ring, 1)
	reservoir_capacity = maxi(p_reservoir, 0)
	_rng.seed = p_seed
	_ring_x.resize(ring_capacity * x_dim)
	_ring_y.resize(ring_capacity * y_dim)
	_ring_tag.resize(ring_capacity)
	_res_x.resize(reservoir_capacity * x_dim)
	_res_y.resize(reservoir_capacity * y_dim)
	_res_tag.resize(reservoir_capacity)


func size() -> int:
	return _ring_count + _res_count


func ring_size() -> int:
	return _ring_count


func reservoir_size() -> int:
	return _res_count


func clear() -> void:
	_ring_count = 0
	_ring_head = 0
	_res_count = 0
	added = 0
	evicted = 0


## Ajoute un exemple. tag : entier libre (ex. masque bootstrap des réseaux d'un ensemble).
func add(x: PackedFloat32Array, y: PackedFloat32Array, tag := 0) -> void:
	if _ring_count == ring_capacity:
		_offer_to_reservoir(_ring_head)
	else:
		_ring_count += 1
	_write(_ring_x, _ring_y, _ring_tag, _ring_head, x, y, tag)
	_ring_head = (_ring_head + 1) % ring_capacity
	added += 1


## L'exemple de la case `slot` de l'anneau va être écrasé : algorithme R de Vitter.
func _offer_to_reservoir(slot: int) -> void:
	evicted += 1
	if reservoir_capacity == 0:
		return
	var dst := -1
	if _res_count < reservoir_capacity:
		dst = _res_count
		_res_count += 1
	else:
		var j := _rng.randi_range(0, evicted - 1)
		if j < reservoir_capacity:
			dst = j
	if dst < 0:
		return
	for k in x_dim:
		_res_x[dst * x_dim + k] = _ring_x[slot * x_dim + k]
	for k in y_dim:
		_res_y[dst * y_dim + k] = _ring_y[slot * y_dim + k]
	_res_tag[dst] = _ring_tag[slot]


func _write(ax: PackedFloat32Array, ay: PackedFloat32Array, at: PackedInt32Array, slot: int,
		x: PackedFloat32Array, y: PackedFloat32Array, tag: int) -> void:
	var nx := mini(x.size(), x_dim)
	var ny := mini(y.size(), y_dim)
	for k in x_dim:
		ax[slot * x_dim + k] = x[k] if k < nx else 0.0
	for k in y_dim:
		ay[slot * y_dim + k] = y[k] if k < ny else 0.0
	at[slot] = tag


## Indice i dans [0, size()) : d'abord l'anneau (du plus ancien au plus récent), puis le réservoir.
func get_x(i: int) -> PackedFloat32Array:
	if i < _ring_count:
		var s := _ring_slot(i)
		return _ring_x.slice(s * x_dim, (s + 1) * x_dim)
	var r := i - _ring_count
	return _res_x.slice(r * x_dim, (r + 1) * x_dim)


func get_y(i: int) -> PackedFloat32Array:
	if i < _ring_count:
		var s := _ring_slot(i)
		return _ring_y.slice(s * y_dim, (s + 1) * y_dim)
	var r := i - _ring_count
	return _res_y.slice(r * y_dim, (r + 1) * y_dim)


func get_tag(i: int) -> int:
	if i < _ring_count:
		return _ring_tag[_ring_slot(i)]
	return _res_tag[i - _ring_count]


## Les n exemples les plus récents (indices), du plus ancien au plus récent.
func recent_indices(n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in range(maxi(_ring_count - n, 0), _ring_count):
		out.append(i)
	return out


func _ring_slot(i: int) -> int:
	# Le plus ancien exemple de l'anneau est en _ring_head quand l'anneau est plein.
	var oldest := _ring_head if _ring_count == ring_capacity else 0
	return (oldest + i) % ring_capacity


## Indices des exemples dont l'étiquette partage au moins un bit avec mask (0 = tous).
func indices_with_tag(mask: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in size():
		if mask == 0 or (get_tag(i) & mask) != 0:
			out.append(i)
	return out


## Tirage uniforme avec remise de n indices.
func sample(n: int, rng: RandomNumberGenerator) -> PackedInt32Array:
	var out := PackedInt32Array()
	var s := size()
	if s == 0:
		return out
	out.resize(n)
	for k in n:
		out[k] = rng.randi() % s
	return out


## Copie indépendante (pour un fil de travail).
func snapshot() -> ReplayBuffer:
	var b := ReplayBuffer.new(0, 0, 1, 0, 1)
	b.x_dim = x_dim
	b.y_dim = y_dim
	b.ring_capacity = ring_capacity
	b.reservoir_capacity = reservoir_capacity
	b.added = added
	b.evicted = evicted
	b._ring_x = _ring_x.duplicate()
	b._ring_y = _ring_y.duplicate()
	b._ring_tag = _ring_tag.duplicate()
	b._ring_count = _ring_count
	b._ring_head = _ring_head
	b._res_x = _res_x.duplicate()
	b._res_y = _res_y.duplicate()
	b._res_tag = _res_tag.duplicate()
	b._res_count = _res_count
	b._rng.state = _rng.state
	return b


# --- Sérialisation ----------------------------------------------------------------------------

func to_dict() -> Dictionary:
	# On ne sauvegarde que les cases occupées.
	return {
		"format": FORMAT, "version": VERSION, "x_dim": x_dim, "y_dim": y_dim,
		"ring_capacity": ring_capacity, "reservoir_capacity": reservoir_capacity,
		"added": added, "evicted": evicted, "ring_count": _ring_count, "ring_head": _ring_head,
		"res_count": _res_count, "rng_state": str(_rng.state),
		"ring_x": Mlp.encode_floats(_ring_x.slice(0, _ring_stored() * x_dim)),
		"ring_y": Mlp.encode_floats(_ring_y.slice(0, _ring_stored() * y_dim)),
		"ring_tag": Array(_ring_tag.slice(0, _ring_stored())),
		"res_x": Mlp.encode_floats(_res_x.slice(0, _res_count * x_dim)),
		"res_y": Mlp.encode_floats(_res_y.slice(0, _res_count * y_dim)),
		"res_tag": Array(_res_tag.slice(0, _res_count)),
	}


## Cases de l'anneau à sauvegarder : toutes si plein (l'ordre circulaire est conservé).
func _ring_stored() -> int:
	return ring_capacity if _ring_count == ring_capacity else _ring_count


static func from_dict(d: Dictionary) -> ReplayBuffer:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return null
	var b := ReplayBuffer.new(int(d.get("x_dim", 0)), int(d.get("y_dim", 0)),
			int(d.get("ring_capacity", 512)), int(d.get("reservoir_capacity", 512)), 1)
	b.added = int(d.get("added", 0))
	b.evicted = int(d.get("evicted", 0))
	b._ring_count = clampi(int(d.get("ring_count", 0)), 0, b.ring_capacity)
	b._ring_head = clampi(int(d.get("ring_head", 0)), 0, b.ring_capacity - 1)
	b._res_count = clampi(int(d.get("res_count", 0)), 0, b.reservoir_capacity)
	b._rng.state = str(d.get("rng_state", "0")).to_int()
	var rx := Mlp.decode_floats(d.get("ring_x", ""))
	var ry := Mlp.decode_floats(d.get("ring_y", ""))
	var rt: Array = d.get("ring_tag", [])
	var stored := b._ring_stored()
	if rx.size() != stored * b.x_dim or ry.size() != stored * b.y_dim or rt.size() != stored:
		return null
	var sx := Mlp.decode_floats(d.get("res_x", ""))
	var sy := Mlp.decode_floats(d.get("res_y", ""))
	var st: Array = d.get("res_tag", [])
	if sx.size() != b._res_count * b.x_dim or sy.size() != b._res_count * b.y_dim or st.size() != b._res_count:
		return null
	for k in rx.size():
		b._ring_x[k] = rx[k]
	for k in ry.size():
		b._ring_y[k] = ry[k]
	for k in rt.size():
		b._ring_tag[k] = int(rt[k])
	for k in sx.size():
		b._res_x[k] = sx[k]
	for k in sy.size():
		b._res_y[k] = sy[k]
	for k in st.size():
		b._res_tag[k] = int(st[k])
	return b
