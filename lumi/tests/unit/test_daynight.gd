extends LumiTest
## DayNight : midi et minuit, brume, crépuscule, lanterne, vent, heure forcée.


func run() -> void:
	var DN: GDScript = load("res://src/world/day_night.gd")
	var dn = DN.new()
	root.add_child(dn)
	dn.setup(Node.new())
	var env: Environment = dn.environment
	check(env != null and env.background_mode == Environment.BG_SKY and env.sky.sky_material is ShaderMaterial, "environnement avec ciel shader")
	check(env.tonemap_mode == Environment.TONE_MAPPER_LINEAR and not env.glow_enabled and not env.fog_enabled and not env.ssao_enabled, "tonemap linéaire, sans glow, brouillard ni SSAO")
	dn.force_hours(12.0)
	check(dn.night < 0.02 and dn.daylight > 0.98, "midi : plein jour (nuit %.2f)" % dn.night)
	var fog_day: Color = dn.fog_color
	check(Vector3(fog_day.r, fog_day.g, fog_day.b).distance_to(Vector3(0.968, 0.945, 0.89)) < 0.02, "brume couleur papier à midi")
	var names := ["lumi_sun_dir", "lumi_sun_color", "lumi_sky_color", "lumi_ground_color", "lumi_shadow_tint", "lumi_fog_color",
		"lumi_fog_near", "lumi_fog_far", "lumi_lamp_pos", "lumi_lamp_color", "lumi_lamp_radius", "lumi_night", "lumi_wind", "lumi_light_level"]
	var all := true
	for n in names:
		all = all and dn.globals.has(n)
	check(all, "les 14 variables globales lumi_* sont écrites")
	check(dn.globals["lumi_sun_color"] is Vector4 and dn.globals["lumi_sun_dir"] is Vector3, "vec4 en Vector4, vec3 en Vector3")
	dn.force_hours(0.0)
	check(dn.night > 0.98, "minuit : nuit (%.2f)" % dn.night)
	var fog_night: Color = dn.fog_color
	var dfog := Vector3(fog_day.r - fog_night.r, fog_day.g - fog_night.g, fog_day.b - fog_night.b).length()
	check(dfog > 0.3, "brume différente la nuit (écart %.2f)" % dfog)
	check(fog_night.b > fog_night.r and fog_night.r > 0.2, "brume nocturne gris-indigo, jamais noire")
	check(dn.sun_dir.y > 0.05 and dn.sun_dir.distance_to(dn.moon_dir.normalized()) < 0.01, "la lumière vient de la lune la nuit")
	dn.force_hours(19.75)
	check(dn.dusk > 0.5, "crépuscule à 19 h 45 (%.2f)" % dn.dusk)
	dn.force_hours(0.0)
	dn.set_lamp(Vector3(1, 1, 7), true)
	var lc: Vector4 = dn.globals["lumi_lamp_color"]
	check(lc.w > 0.95 and dn.globals["lumi_lamp_pos"] == Vector3(1, 1, 7), "lanterne allumée la nuit (intensité %.2f)" % lc.w)
	dn.force_hours(12.0)
	lc = dn.globals["lumi_lamp_color"]
	check(lc.w > 0.2 and lc.w < 0.3, "lanterne discrète le jour (%.2f)" % lc.w)
	dn.set_lamp(Vector3(1, 1, 7), false)
	check(float(dn.globals["lumi_lamp_color"].w) == 0.0, "lanterne éteinte")
	check(dn.wind >= 0.2 and dn.wind <= 0.9 and is_equal_approx(DN.shared_wind, dn.wind), "vent entre 0,2 et 0,9 (%.2f), partagé" % dn.wind)
	var clock = root.get_node("SimClock")
	dn.force_hours(-1.0)
	check(absf(dn.hours - clock.hours()) < 0.01, "force_hours(-1) rend la main à l'horloge")
	clock.world_time += 3600.0
	await frames(10)
	check(absf(dn.hours - clock.hours()) < 0.01, "mise à jour périodique depuis SimClock")
	dn.queue_free()
