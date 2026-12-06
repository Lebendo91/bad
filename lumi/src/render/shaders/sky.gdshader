// LUMI — ciel de papier : dégradé crème le jour, indigo doux la nuit, soleil et lune dessinés,
// étoiles qui scintillent, lueur rosée au crépuscule. L'horizon se confond avec la brume.
shader_type sky;

#include "res://src/render/shaders/lumi_common.gdshaderinc"

uniform vec4 zenith_day = vec4(0.86, 0.92, 0.93, 1.0);
uniform vec4 zenith_night = vec4(0.17, 0.19, 0.31, 1.0);
uniform vec4 dusk_tint = vec4(0.98, 0.78, 0.72, 1.0);
uniform float dusk = 0.0;
uniform vec3 moon_dir = vec3(-0.3, 0.6, -0.4);

float star_hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 hor = lumi_fog_color.rgb;
	vec3 zen = mix(zenith_day.rgb, zenith_night.rgb, lumi_night);
	vec3 col = mix(hor, zen, smoothstep(0.02, 0.65, h));
	// Lueur du crépuscule autour du soleil, près de l'horizon.
	float sd = dot(d, normalize(lumi_sun_dir));
	col = mix(col, dusk_tint.rgb, dusk * pow(max(sd, 0.0), 4.0) * (1.0 - smoothstep(0.0, 0.55, h)));
	// Soleil : disque pâle cerclé d'un trait.
	float sun_r = 0.9988;
	float sun_fill = smoothstep(sun_r - 0.00015, sun_r + 0.00005, sd);
	float sun_ring = smoothstep(sun_r - 0.0006, sun_r - 0.0003, sd) - sun_fill;
	float day = 1.0 - lumi_night;
	col = mix(col, vec3(1.0, 0.975, 0.9), sun_fill * day);
	col = mix(col, vec3(0.93, 0.76, 0.62), clamp(sun_ring, 0.0, 1.0) * day * 0.8);
	// Lune.
	float md = dot(d, normalize(moon_dir));
	float moon_fill = smoothstep(0.99905, 0.9992, md);
	float crescent = smoothstep(0.99905, 0.9992, dot(d, normalize(moon_dir + vec3(0.012, 0.006, 0.0))));
	col = mix(col, vec3(0.98, 0.95, 0.84), moon_fill * (1.0 - crescent * 0.85) * lumi_night);
	// Étoiles (seulement au-dessus de l'horizon).
	if (lumi_night > 0.02 && h > 0.0) {
		vec3 p = d * 70.0;
		vec3 cell = floor(p);
		float r = star_hash(cell);
		if (r > 0.972) {
			vec3 c = cell + vec3(0.5) + (vec3(star_hash(cell + 1.3), star_hash(cell + 2.7), star_hash(cell + 4.1)) - 0.5) * 0.6;
			float s = 1.0 - smoothstep(0.03, 0.11, length(p - c));
			float tw = 0.65 + 0.35 * sin(TIME * (1.0 + r * 3.0) + r * 60.0);
			col = mix(col, vec3(1.0, 0.96, 0.86), s * tw * lumi_night * smoothstep(0.03, 0.25, h));
		}
	}
	COLOR = lumi_out(col);
}
