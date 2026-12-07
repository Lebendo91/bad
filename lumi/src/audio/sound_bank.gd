class_name SoundBank
extends RefCounted
## Banque de sons générés une fois au démarrage, dans un fil de travail (non bloquant).

var sounds := {}           ## nom -> AudioStreamWAV
var variants := {}         ## nom -> Array[AudioStreamWAV]
var ready := false
var _task := -1


func generate_async() -> void:
	_task = WorkerThreadPool.add_task(_generate, false, "Génération des sons")


func poll() -> bool:
	if ready:
		return true
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		ready = true
	return ready


func _generate() -> void:
	var s := {}
	s["thump"] = Synth.to_wav(Synth.noise_burst(0.18, 0.002, 0.05, 600.0, 3, 120.0, 0.9))
	s["clack"] = Synth.to_wav(Synth.bell([1800.0, 2900.0], [0.02, 0.012], [1.0, 0.5], 0.08, 5))
	s["thud"] = Synth.to_wav(Synth.noise_burst(0.22, 0.002, 0.06, 400.0, 7, 90.0, 1.0))
	s["tink"] = Synth.to_wav(Synth.bell([3200.0, 5100.0], [0.09, 0.05], [1.0, 0.4], 0.3, 9))
	s["ting"] = Synth.to_wav(Synth.bell([2400.0, 4010.0, 5900.0], [0.25, 0.12, 0.06], [1.0, 0.5, 0.25], 0.7, 11))
	s["tonk"] = Synth.to_wav(Synth.bell([620.0, 1510.0, 2370.0], [0.12, 0.07, 0.04], [1.0, 0.6, 0.3], 0.4, 13))
	s["thock"] = Synth.to_wav(Synth.noise_burst(0.14, 0.001, 0.03, 900.0, 15, 300.0, 0.7))
	s["tap"] = Synth.to_wav(Synth.noise_burst(0.08, 0.001, 0.02, 1500.0, 17, 500.0, 0.4))
	s["rustle"] = Synth.to_wav(Synth.rustle(0.65, 19))
	s["chime"] = Synth.to_wav(_chime())
	s["creak"] = Synth.to_wav(Synth.creak(21))
	s["munch"] = Synth.to_wav(Synth.munch(23))
	s["splash"] = Synth.to_wav(Synth.splash(0.6, 25))
	s["splash_small"] = Synth.to_wav(Synth.splash(0.3, 27, true))
	s["pour"] = Synth.to_wav(Synth.splash(0.9, 29, true))
	s["plop"] = Synth.to_wav(Synth.plop(31))
	s["pop"] = Synth.to_wav(Synth.noise_burst(0.12, 0.001, 0.025, 2500.0, 33, 700.0, 0.5))
	s["sparkle"] = Synth.to_wav(Synth.sparkle(35))
	s["wind"] = Synth.to_wav(Synth.wind_loop(9.0, 37), true)
	s["brook"] = Synth.to_wav(Synth.brook_loop(6.0, 39), true)
	s["crickets"] = Synth.to_wav(Synth.crickets_loop(5.0, 41), true)
	var v := {}
	var steps := {"step_grass": 900.0, "step_path": 1800.0, "step_wood": 700.0, "step_sand": 1300.0, "step_water": 2200.0}
	for name in steps:
		var arr: Array[AudioStreamWAV] = []
		for k in 3:
			if name == "step_water":
				arr.append(Synth.to_wav(Synth.splash(0.16, 50 + k, true)))
			elif name == "step_wood":
				arr.append(Synth.to_wav(Synth.noise_burst(0.07, 0.001, 0.015, steps[name], 60 + k, 260.0 + k * 20.0, 0.5)))
			else:
				arr.append(Synth.to_wav(Synth.noise_burst(0.07, 0.002, 0.02, steps[name], 70 + k * 3)))
		v[name] = arr
	var chirps: Array[AudioStreamWAV] = []
	for k in 6:
		chirps.append(Synth.to_wav(Synth.chirp(100 + k * 7)))
	v["chirp"] = chirps
	var croaks: Array[AudioStreamWAV] = []
	for k in 3:
		croaks.append(Synth.to_wav(Synth.croak(43 + k * 5)))
	v["croak"] = croaks
	sounds = s
	variants = v


static func _chime() -> PackedFloat32Array:
	var dur := 2.2
	var n := int(dur * Synth.RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var notes := [[1046.5, 0.0], [1318.5, 0.18], [1568.0, 0.33], [1318.5, 0.62], [2093.0, 0.8]]
	for i in n:
		var t := float(i) / Synth.RATE
		var s := 0.0
		for nt in notes:
			var t0: float = nt[1]
			if t >= t0:
				var lt := t - t0
				s += (sin(TAU * float(nt[0]) * lt) + 0.3 * sin(TAU * float(nt[0]) * 2.76 * lt)) * exp(-lt / 0.6)
		out[i] = s * 0.25
	return out


func get_sound(name: String) -> AudioStream:
	if not ready:
		return null
	if variants.has(name):
		var arr: Array = variants[name]
		return arr[randi() % arr.size()]
	return sounds.get(name)
