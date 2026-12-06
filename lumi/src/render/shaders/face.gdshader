// LUMI — tête et visage dessinés par fonctions de distance signée.
// Le visage occupe la face -Z de l'ellipsoïde (l'avant du personnage). Chaque trait est piloté
// par un paramètre continu (émotions, parole, regard) : aucune texture, aucun saut d'image.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, fog_disabled;

#include "res://src/render/shaders/lumi_common.gdshaderinc"

uniform vec3 head_radii = vec3(0.21, 0.19, 0.2);
uniform vec4 skin = vec4(0.984, 0.953, 0.894, 1.0);
uniform vec4 ink = vec4(0.231, 0.184, 0.165, 1.0);
uniform vec4 mouth_in = vec4(0.56, 0.29, 0.31, 1.0);
uniform vec4 tongue = vec4(0.93, 0.56, 0.59, 1.0);
uniform vec4 cheek = vec4(0.957, 0.655, 0.639, 1.0);

uniform float eye_open = 1.0;     // 0 fermé .. 1 ouvert
uniform float eye_smile = 0.0;    // fermés en arc heureux (^ ^)
uniform float eye_size = 1.0;     // 1.2 : surprise
uniform vec2 gaze = vec2(0.0);    // direction du regard (-1..1)
uniform float brow_alpha = 0.0;
uniform float brow_angle = 0.0;   // +1 froncé (colère/frustration), -1 inquiet/triste
uniform float brow_raise = 0.0;
uniform float mouth_open = 0.0;
uniform float mouth_curve = 0.3;  // +1 sourire, -1 moue
uniform float mouth_width = 1.0;
uniform float mouth_round = 0.0;  // 1 : bouche en « o »
uniform float blush = 0.4;
uniform float hatch_strength = 0.25;

varying vec3 v_obj;

void vertex() {
	v_obj = VERTEX;
}

float sd_ellipse(vec2 p, vec2 c, vec2 r) {
	vec2 q = (p - c) / r;
	return (length(q) - 1.0) * min(r.x, r.y);
}

float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

// Distance à une parabole y = cy + k * (x - cx)^2 limitée à |x - cx| < half_w.
float sd_arc(vec2 p, vec2 c, float k, float half_w) {
	float x = clamp(p.x, c.x - half_w, c.x + half_w);
	float y = c.y + k * (x - c.x) * (x - c.x);
	return length(p - vec2(x, y));
}

float fill(float d) {
	float w = max(fwidth(d), 0.0015);
	return 1.0 - smoothstep(-w, w, d);
}

void fragment() {
	vec2 f = vec2(v_obj.x / head_radii.x, v_obj.y / head_radii.y);
	float facing = -v_obj.z / head_radii.z;
	float on_face = smoothstep(0.15, 0.4, facing);

	vec3 base = skin.rgb;
	// Joues roses (sous l'éclairage, elles font partie de la peau).
	for (int s = -1; s <= 1; s += 2) {
		float dc = sd_ellipse(f, vec2(float(s) * 0.56, -0.2), vec2(0.15, 0.085));
		float soft = 1.0 - smoothstep(-0.04, 0.03, dc);
		base = mix(base, cheek.rgb, soft * blush * 0.6 * on_face);
	}

	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 to_cam = normalize(-(INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz);
	vec3 col = lumi_shade(base, n, wp, to_cam, FRAGCOORD.xy, hatch_strength, 0.12);
	float light_k = mix(0.85, 1.0, smoothstep(-0.1, 0.2, dot(n, normalize(lumi_sun_dir))));
	vec3 ink_col = ink.rgb * light_k;

	float ink_a = 0.0;
	float white_a = 0.0;
	float open = clamp(eye_open, 0.0, 1.0);
	for (int s = -1; s <= 1; s += 2) {
		float sx = float(s);
		vec2 c = vec2(sx * 0.36 + gaze.x * 0.06, -0.02 + gaze.y * 0.05);
		vec2 r = vec2(0.115, 0.165) * eye_size;
		// Œil ouvert : ellipse sombre écrasée par les paupières.
		vec2 ro = vec2(r.x, max(r.y * open, 0.001));
		float d_eye = sd_ellipse(f, c, ro);
		float open_a = fill(d_eye) * smoothstep(0.18, 0.35, open);
		// Œil fermé : arc (heureux = bosse vers le haut, repos = creux).
		float k = mix(2.6, -5.0, eye_smile);
		float d_closed = sd_arc(f, c + vec2(0.0, -0.02 + eye_smile * 0.03), k, r.x * 0.95) - 0.024;
		float closed_a = fill(d_closed) * (1.0 - smoothstep(0.18, 0.35, open));
		ink_a = max(ink_a, max(open_a, closed_a));
		// Reflets (seulement si l'œil est assez ouvert).
		float hl = fill(sd_ellipse(f, c + vec2(0.035, 0.06 * open) * eye_size, vec2(0.042, 0.048) * eye_size));
		hl = max(hl, fill(sd_ellipse(f, c + vec2(-0.032, -0.07 * open) * eye_size, vec2(0.018, 0.02) * eye_size)));
		white_a = max(white_a, hl * smoothstep(0.45, 0.7, open));
		// Sourcils.
		vec2 bc = vec2(sx * 0.36, 0.27 + brow_raise * 0.06);
		float ang = -sx * brow_angle * 0.32;
		vec2 dir = vec2(cos(ang), sin(ang)) * 0.085;
		float d_brow = sd_segment(f, bc - dir, bc + dir) - 0.02;
		ink_a = max(ink_a, fill(d_brow) * brow_alpha);
	}

	// Bouche.
	vec2 mc = vec2(0.0, -0.34);
	float w = 0.12 * mouth_width;
	float mo = clamp(mouth_open, 0.0, 1.0);
	// Trait fermé (sourire ou moue).
	float k_line = mouth_curve * 3.2;
	float d_line = sd_arc(f, mc + vec2(0.0, -mouth_curve * 0.03), k_line, w) - 0.022;
	float line_a = fill(d_line) * (1.0 - smoothstep(0.05, 0.2, mo));
	// Bouche ouverte : demi-ellipse (« D » couché) ou rond (« o »).
	float top = mc.y + 0.012 + max(mouth_curve, 0.0) * 0.012;
	vec2 oc = mc + vec2(0.0, -mo * 0.03);
	float d_d = max(sd_ellipse(f, vec2(0.0, top), vec2(w * 0.95, 0.03 + mo * 0.11)), f.y - top);
	float d_o = sd_ellipse(f, oc, vec2(0.04 + mo * 0.035, 0.045 + mo * 0.06));
	float d_open = mix(d_d, d_o, mouth_round);
	float open_mouth = fill(d_open) * smoothstep(0.05, 0.2, mo);
	float outline_mouth = fill(abs(d_open) - 0.014) * smoothstep(0.05, 0.2, mo);
	float tongue_a = fill(sd_ellipse(f, oc + vec2(0.0, -0.05 - mo * 0.05), vec2(w * 0.55, 0.05))) * open_mouth * (1.0 - mouth_round * 0.6);

	col = mix(col, mouth_in.rgb * light_k, open_mouth * on_face);
	col = mix(col, tongue.rgb * light_k, tongue_a * on_face);
	col = mix(col, ink_col, max(max(ink_a, line_a), outline_mouth) * on_face);
	col = mix(col, vec3(1.0, 0.995, 0.97), white_a * on_face);

	col = lumi_fog(col, length(VERTEX));
	ALBEDO = lumi_out(col);
}
