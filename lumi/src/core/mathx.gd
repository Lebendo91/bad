class_name MathX
## Petits outils mathématiques partagés (fonctions pures, sans état).


## Amortissement exponentiel indépendant de la cadence d'images.
static func damp(a: float, b: float, lambda: float, dt: float) -> float:
	return lerpf(a, b, 1.0 - exp(-lambda * dt))


static func damp_v3(a: Vector3, b: Vector3, lambda: float, dt: float) -> Vector3:
	return a.lerp(b, 1.0 - exp(-lambda * dt))


static func damp_angle(a: float, b: float, lambda: float, dt: float) -> float:
	return lerp_angle(a, b, 1.0 - exp(-lambda * dt))


## Ressort critique amorti. state = [position, vitesse]. Renvoie le nouvel état.
static func spring(pos: float, vel: float, target: float, freq: float, damping: float, dt: float) -> Vector2:
	var omega := TAU * freq
	var f := 1.0 + 2.0 * dt * damping * omega
	var oo := omega * omega
	var hoo := dt * oo
	var hhoo := dt * hoo
	var det_inv := 1.0 / (f + hhoo)
	var new_pos := (f * pos + dt * vel + hhoo * target) * det_inv
	var new_vel := (vel + hoo * (target - pos)) * det_inv
	return Vector2(new_pos, new_vel)


static func remap_clamped(v: float, a0: float, a1: float, b0: float, b1: float) -> float:
	if is_equal_approx(a0, a1):
		return b0
	return lerpf(b0, b1, clampf((v - a0) / (a1 - a0), 0.0, 1.0))


## Hachage entier déterministe -> [0, 1).
static func hash01(n: int) -> float:
	var x := n * 0x27d4eb2d
	x = (x ^ (x >> 15)) * 0x85ebca6b
	x = x ^ (x >> 13)
	return float(x & 0xFFFFFF) / float(0x1000000)


static func hash2(x: int, y: int, seed: int = 0) -> float:
	return hash01(x * 73856093 ^ y * 19349663 ^ seed * 83492791)


## Bruit de valeur 2D lisse (déterministe), valeurs dans [0, 1].
static func value_noise(x: float, y: float, seed: int = 0) -> float:
	var xi := floori(x)
	var yi := floori(y)
	var xf := x - xi
	var yf := y - yi
	var u := xf * xf * (3.0 - 2.0 * xf)
	var v := yf * yf * (3.0 - 2.0 * yf)
	var a := hash2(xi, yi, seed)
	var b := hash2(xi + 1, yi, seed)
	var c := hash2(xi, yi + 1, seed)
	var d := hash2(xi + 1, yi + 1, seed)
	return lerpf(lerpf(a, b, u), lerpf(c, d, u), v)


## Bruit fractal (fBm) dans [0, 1].
static func fbm(x: float, y: float, octaves: int = 3, seed: int = 0) -> float:
	var total := 0.0
	var amp := 0.5
	var norm := 0.0
	var fx := x
	var fy := y
	for i in octaves:
		total += value_noise(fx, fy, seed + i * 17) * amp
		norm += amp
		amp *= 0.5
		fx *= 2.03
		fy *= 2.03
	return total / norm


## Tirage gaussien (Box-Muller) avec un générateur fourni.
static func gauss(rng: RandomNumberGenerator, mean := 0.0, sd := 1.0) -> float:
	var u1 := maxf(rng.randf(), 1e-9)
	var u2 := rng.randf()
	return mean + sd * sqrt(-2.0 * log(u1)) * cos(TAU * u2)


## Choix softmax : renvoie l'indice choisi. temperature > 0.
static func softmax_pick(scores: PackedFloat32Array, temperature: float, rng: RandomNumberGenerator) -> int:
	if scores.is_empty():
		return -1
	var t := maxf(temperature, 1e-3)
	var m := scores[0]
	for s in scores:
		m = maxf(m, s)
	var weights := PackedFloat32Array()
	var total := 0.0
	for s in scores:
		var w := exp((s - m) / t)
		weights.append(w)
		total += w
	var r := rng.randf() * total
	for i in weights.size():
		r -= weights[i]
		if r <= 0.0:
			return i
	return weights.size() - 1


static func softmax_probs(scores: PackedFloat32Array, temperature: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if scores.is_empty():
		return out
	var t := maxf(temperature, 1e-3)
	var m := scores[0]
	for s in scores:
		m = maxf(m, s)
	var total := 0.0
	for s in scores:
		var w := exp((s - m) / t)
		out.append(w)
		total += w
	for i in out.size():
		out[i] /= total
	return out


static func flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


static func flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Graine stable dérivée d'un texte (identique d'une exécution à l'autre).
static func seed_from(text: String, base: int = 0) -> int:
	var h := 2166136261
	for i in text.length():
		h = (h ^ text.unicode_at(i)) * 16777619
		h &= 0x7FFFFFFF
	return (h ^ base) & 0x7FFFFFFF
