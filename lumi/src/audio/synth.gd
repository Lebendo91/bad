class_name Synth
## Synthèse sonore procédurale (aucun fichier audio externe). Fonctions pures, utilisables
## dans un fil de travail. Mono, 22 050 Hz, 16 bits.

const RATE := 22050


## Générateur pseudo-aléatoire congruentiel (déterministe). Nommé Lcg pour ne pas masquer
## la classe native Noise de Godot.
class Lcg:
	var state := 22222

	func _init(seed: int) -> void:
		state = seed if seed != 0 else 1

	func next() -> float:
		state = (state * 1103515245 + 12345) & 0x7FFFFFFF
		return float(state) / float(0x3FFFFFFF) - 1.0


static func to_wav(samples: PackedFloat32Array, loop := false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var s := int(clampf(samples[i], -1.0, 1.0) * 32000.0)
		bytes.encode_s16(i * 2, s)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = samples.size()
	return w


static func _env(t: float, attack: float, decay: float) -> float:
	if t < attack:
		return t / maxf(attack, 1e-5)
	return exp(-(t - attack) / maxf(decay, 1e-5))


## Somme de partiels sinusoïdaux amortis (cloches, tasses, carillon).
static func bell(freqs: Array, decays: Array, gains: Array, dur: float, seed := 1) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var nz := Lcg.new(seed)
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for k in freqs.size():
			s += sin(TAU * float(freqs[k]) * t) * float(gains[k]) * _env(t, 0.002, float(decays[k]))
		s += nz.next() * 0.04 * _env(t, 0.001, 0.01)
		out[i] = s
	return _normalize(out, 0.7)


## Bruit filtré (passe-bas à un pôle) avec enveloppe : frottements, chocs mats, pas.
static func noise_burst(dur: float, attack: float, decay: float, cutoff: float, seed := 1, body_freq := 0.0, body_gain := 0.0) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var nz := Lcg.new(seed)
	var a := 1.0 - exp(-TAU * cutoff / RATE)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp += a * (nz.next() - lp)
		var s := lp * _env(t, attack, decay)
		if body_freq > 0.0:
			s += sin(TAU * body_freq * t * (1.0 - t * 0.8)) * body_gain * _env(t, 0.002, decay * 0.8)
		out[i] = s
	return _normalize(out, 0.75)


static func rustle(dur: float, seed := 3) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var nz := Lcg.new(seed)
	var hp := 0.0
	var prev := 0.0
	var flutter := 0.0
	for i in n:
		var t := float(i) / RATE
		var x := nz.next()
		hp = 0.9 * (hp + x - prev)
		prev = x
		if i % 400 == 0:
			flutter = 0.4 + 0.6 * absf(nz.next())
		var env := sin(PI * clampf(t / dur, 0.0, 1.0))
		out[i] = hp * env * flutter * 0.6
	return _normalize(out, 0.55)


static func splash(dur: float, seed := 5, small := false) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var nz := Lcg.new(seed)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var cutoff := lerpf(3500.0, 500.0, clampf(t / dur, 0.0, 1.0))
		var a := 1.0 - exp(-TAU * cutoff / RATE)
		lp += a * (nz.next() - lp)
		var s := lp * _env(t, 0.004, dur * 0.3)
		# Petites bulles.
		var bt := fmod(t * 9.0, 1.0)
		s += sin(TAU * (600.0 + 900.0 * bt) * t) * 0.15 * _env(bt / 9.0, 0.001, 0.015) * (0.0 if small else 1.0)
		out[i] = s
	return _normalize(out, 0.6 if not small else 0.4)


static func plop(seed := 7) -> PackedFloat32Array:
	var n := int(0.16 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(520.0, 160.0, t / 0.16)
		ph += TAU * f / RATE
		out[i] = sin(ph) * _env(t, 0.003, 0.05)
	return _normalize(out, 0.6)


static func creak(seed := 9) -> PackedFloat32Array:
	var n := int(0.55 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var nz := Lcg.new(seed)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := 170.0 - 40.0 * t + sin(t * 40.0) * 8.0
		ph += TAU * f / RATE
		var saw := fmod(ph / TAU, 1.0) * 2.0 - 1.0
		out[i] = (saw * 0.5 + nz.next() * 0.15) * sin(PI * t / 0.55) * 0.5
	return _normalize(out, 0.35)


static func munch(seed := 11) -> PackedFloat32Array:
	var n := int(0.45 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var nz := Lcg.new(seed)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := fmod(t, 0.15) / 0.15
		lp += 0.35 * (nz.next() - lp)
		out[i] = lp * _env(k * 0.15, 0.003, 0.03)
	return _normalize(out, 0.45)


static func sparkle(seed := 13) -> PackedFloat32Array:
	var n := int(0.9 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var notes := [2093.0, 2637.0, 3136.0, 2349.0, 3520.0]
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for k in notes.size():
			var t0 := k * 0.12
			if t >= t0:
				s += sin(TAU * float(notes[k]) * (t - t0)) * _env(t - t0, 0.002, 0.12)
		out[i] = s * 0.3
	return _normalize(out, 0.4)


## Boucle de vent : bruit doublement filtré, souffle lent, raccord sans couture.
static func wind_loop(dur: float, seed := 17) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var nz := Lcg.new(seed)
	var lp1 := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		lp1 += 0.03 * (nz.next() - lp1)
		lp2 += 0.03 * (lp1 - lp2)
		var gust := 0.55 + 0.25 * sin(TAU * t / dur) + 0.2 * sin(TAU * 3.0 * t / dur + 1.3)
		out[i] = lp2 * gust * 6.0
	_crossfade_loop(out, int(0.5 * RATE))
	return _normalize(out, 0.5)


## Boucle de ruisseau : murmure + gargouillis aléatoires.
static func brook_loop(dur: float, seed := 19) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var nz := Lcg.new(seed)
	var lp := 0.0
	var bub_t := 0.0
	var bub_f := 800.0
	for i in n:
		var t := float(i) / RATE
		lp += 0.12 * (nz.next() - lp)
		var s := lp * 0.8
		if t > bub_t + 0.09 and absf(nz.next()) > 0.9995:
			bub_t = t
			bub_f = 500.0 + absf(nz.next()) * 1200.0
		var bt := t - bub_t
		if bt < 0.06:
			s += sin(TAU * bub_f * (1.0 + bt * 6.0) * bt) * _env(bt, 0.002, 0.02) * 0.5
		out[i] = s
	_crossfade_loop(out, int(0.4 * RATE))
	return _normalize(out, 0.45)


## Boucle de grillons (nuit).
static func crickets_loop(dur: float, seed := 23) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var nz := Lcg.new(seed)
	var voices := 3
	var periods: Array = []
	var offsets: Array = []
	var freqs: Array = []
	for v in voices:
		periods.append(0.55 + absf(nz.next()) * 0.5)
		offsets.append(absf(nz.next()))
		freqs.append(4200.0 + absf(nz.next()) * 900.0)
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for v in voices:
			var ph := fmod(t / float(periods[v]) + float(offsets[v]), 1.0)
			if ph < 0.18:
				var pulse := 0.5 + 0.5 * sin(TAU * 32.0 * t)
				s += sin(TAU * float(freqs[v]) * t) * pulse * sin(PI * ph / 0.18) * (0.6 + v * 0.2)
		out[i] = s * 0.3
	_crossfade_loop(out, int(0.2 * RATE))
	return _normalize(out, 0.25)


## Petit gazouillis d'oiseau (joué de temps en temps le jour).
static func chirp(seed: int) -> PackedFloat32Array:
	var nz := Lcg.new(seed)
	var notes := 2 + int(absf(nz.next()) * 4.0)
	var dur := notes * 0.11 + 0.1
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var base := 2400.0 + absf(nz.next()) * 1500.0
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var k := int(t / 0.11)
		var lt := fmod(t, 0.11)
		var f := base * (1.0 + 0.25 * sin(k * 2.1 + seed)) * (1.0 + lt * 3.0)
		ph += TAU * f / RATE
		out[i] = sin(ph) * sin(PI * clampf(lt / 0.08, 0.0, 1.0)) * (1.0 if lt < 0.08 else 0.0)
	return _normalize(out, 0.35)


## Syllabe de babillage : voyelle douce (deux formants), hauteur et durée données.
static func blip(pitch: float, dur: float, vowel: int, seed := 29) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var formants := [[700.0, 1200.0], [400.0, 2000.0], [300.0, 2300.0], [500.0, 900.0], [350.0, 800.0]]
	var fm: Array = formants[vowel % formants.size()]
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := pitch * (1.0 + 0.04 * sin(TAU * 6.0 * t))
		ph += TAU * f / RATE
		# Onde riche filtrée grossièrement par deux résonances.
		var s := sin(ph) * 0.6 + sin(ph * 2.0) * 0.25 + sin(ph * 3.0) * 0.12
		s *= 0.7 + 0.3 * sin(TAU * float(fm[0]) * t) * 0.3 + 0.2 * sin(TAU * float(fm[1]) * t) * 0.15
		var env := smoothstep(0.0, 0.012, t) * (1.0 - smoothstep(dur * 0.55, dur, t))
		out[i] = s * env
	return _normalize(out, 0.5)


## Coassement de grenouille (« rê-ribit ») : deux ou trois syllabes rauques, graves et douces.
static func croak(seed := 43) -> PackedFloat32Array:
	var nz := Lcg.new(seed)
	var f0 := 135.0 + absf(nz.next()) * 55.0
	var bright := 0.15 + absf(nz.next()) * 0.12
	# Syllabes : début (s), durée (s), hauteur relative.
	var starts := PackedFloat32Array([0.0, 0.15])
	var lens := PackedFloat32Array([0.11, 0.17])
	var pitches := PackedFloat32Array([1.0, 1.14])
	if absf(nz.next()) > 0.55:
		starts.append(0.37)
		lens.append(0.1)
		pitches.append(0.95)
	var dur := starts[starts.size() - 1] + lens[lens.size() - 1] + 0.05
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := 0.0
		var pitch := 1.0
		for k in starts.size():
			var lt := t - starts[k]
			if lt >= 0.0 and lt < lens[k]:
				env = pow(sin(PI * lt / lens[k]), 0.7)
				pitch = pitches[k] * (1.0 + 0.08 * (1.0 - lt / lens[k]))
		ph += TAU * f0 * pitch / RATE
		# Dent de scie adoucie + grain rauque (modulation rapide), deux passe-bas : timbre rond.
		var saw := fmod(ph / TAU, 1.0) * 2.0 - 1.0
		var rasp := 0.55 + 0.45 * sin(TAU * 38.0 * t)
		lp += 0.22 * (saw * env * rasp - lp)
		lp2 += 0.35 * (lp - lp2)
		out[i] = lp2 + sin(ph * 3.0) * bright * env * rasp * 0.3
	return _normalize(out, 0.5)


static func _crossfade_loop(buf: PackedFloat32Array, fade: int) -> void:
	var n := buf.size()
	fade = mini(fade, n / 2)
	for i in fade:
		var w := float(i) / fade
		buf[i] = buf[i] * w + buf[n - fade + i] * (1.0 - w)
	buf.resize(n - fade)


static func _normalize(buf: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0
	for s in buf:
		m = maxf(m, absf(s))
	if m > 1e-6:
		var k := peak / m
		for i in buf.size():
			buf[i] *= k
	return buf
