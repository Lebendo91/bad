// LUMI — fonctions de rendu communes (éclairage « illustration », brume papier).
// Toutes les couleurs sont manipulées en espace sRGB (valeurs de la palette) ; la conversion
// éventuelle vers l'espace de travail du moteur de rendu se fait à la sortie (lumi_out).

global uniform vec3 lumi_sun_dir;
global uniform vec4 lumi_sun_color;
global uniform vec4 lumi_sky_color;
global uniform vec4 lumi_ground_color;
global uniform vec4 lumi_shadow_tint;
global uniform vec4 lumi_fog_color;
global uniform float lumi_fog_near;
global uniform float lumi_fog_far;
global uniform vec3 lumi_lamp_pos;
global uniform vec4 lumi_lamp_color;
global uniform float lumi_lamp_radius;
global uniform float lumi_night;
global uniform float lumi_wind;
global uniform float lumi_light_level;

vec3 lumi_out(vec3 c) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return c;
#else
	vec3 lo = c * (1.0 / 12.92);
	vec3 hi = pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4));
	return mix(hi, lo, vec3(lessThan(c, vec3(0.04045))));
#endif
}

float lumi_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float lumi_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = lumi_hash(i);
	float b = lumi_hash(i + vec2(1.0, 0.0));
	float c = lumi_hash(i + vec2(0.0, 1.0));
	float d = lumi_hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Hachures diagonales en espace écran, légèrement tremblées, visibles dans l'ombre.
float lumi_hatch(vec2 frag, float amount) {
	if (amount <= 0.001) {
		return 0.0;
	}
	float wobble = lumi_noise(frag * 0.035) * 3.0;
	float line = fract((frag.x + frag.y + wobble) / 7.0);
	float stroke = 1.0 - smoothstep(0.0, 0.22, abs(line - 0.5) - 0.28);
	return stroke * amount;
}

// Éclairage illustratif : rampe à deux tons, ombres teintées (jamais grises), ciel/sol,
// liseré clair, lanterne quantifiée.
vec3 lumi_shade(vec3 base, vec3 n, vec3 world_pos, vec3 to_cam, vec2 frag, float hatch_strength, float rim_strength) {
	vec3 l = normalize(lumi_sun_dir);
	float ndl = dot(n, l);
	float lit = smoothstep(-0.04, 0.10, ndl);
	float up = n.y * 0.5 + 0.5;
	vec3 hemi = mix(lumi_ground_color.rgb, lumi_sky_color.rgb, up);
	vec3 shadow_col = base * lumi_shadow_tint.rgb * mix(vec3(1.0), hemi, 0.35);
	vec3 light_col = base * mix(vec3(1.0), lumi_sun_color.rgb, 0.85) * mix(0.92, 1.0, up);
	vec3 col = mix(shadow_col, light_col, lit);
	// Hachures dans la partie ombrée.
	float h = lumi_hatch(frag, hatch_strength * (1.0 - lit));
	col = mix(col, col * 0.82, h);
	// Liseré clair sur le bord éclairé (aspect papier).
	float fres = pow(1.0 - clamp(dot(n, to_cam), 0.0, 1.0), 3.0);
	col += fres * rim_strength * lit * vec3(1.0, 0.98, 0.92) * (1.0 - lumi_night * 0.7);
	// Lanterne (lumière chaude en deux paliers, comme une aquarelle).
	if (lumi_lamp_color.a > 0.001) {
		float d = distance(world_pos, lumi_lamp_pos);
		float f = 1.0 - smoothstep(lumi_lamp_radius * 0.35, lumi_lamp_radius, d);
		f = smoothstep(0.0, 0.08, f) * 0.55 + smoothstep(0.45, 0.6, f) * 0.45;
		col += base * lumi_lamp_color.rgb * f * lumi_lamp_color.a;
	}
	return col;
}

vec3 lumi_fog(vec3 col, float dist) {
	float f = smoothstep(lumi_fog_near, lumi_fog_far, dist);
	return mix(col, lumi_fog_color.rgb, f * 0.96);
}
