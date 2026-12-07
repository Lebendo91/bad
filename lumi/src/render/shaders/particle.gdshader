// LUMI — particules dessinées : bouffée, feuille, goutte, aigrette, étoile, éclaboussure.
// Une seule MultiMesh remplie sur le CPU (FxLayer) : chaque instance est un panneau face à la
// caméra (même technique que glow_sprite) ; la forme est tracée dans le fragment, avec un fin
// trait d'encre. Aucune texture.
//   INSTANCE_CUSTOM.x = rotation dans le plan du panneau (rad)
//   INSTANCE_CUSTOM.y = forme (0 bouffée, 1 feuille, 2 goutte, 3 aigrette, 4 étoile, 5 éclaboussure)
//   INSTANCE_CUSTOM.z = graine (0..1) : irrégularités propres à chaque particule
//   INSTANCE_CUSTOM.w = retournement (-1..1) : largeur apparente (voltige des feuilles)
//   COLOR.rgb = couleur sRGB de remplissage, COLOR.a = opacité (fondu)
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled;

#include "res://src/render/shaders/lumi_common.gdshaderinc"

uniform vec4 ink_color = vec4(0.357, 0.29, 0.267, 1.0);   // Palette.INK
uniform float ink_width = 0.075;                          // demi-épaisseur maximale du trait (unités du panneau)

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	// Retournement (largeur apparente) puis rotation dans le plan du panneau.
	vec2 q = VERTEX.xy * vec2(INSTANCE_CUSTOM.w, 1.0);
	float c = cos(INSTANCE_CUSTOM.x);
	float s = sin(INSTANCE_CUSTOM.x);
	VERTEX.xy = vec2(c * q.x - s * q.y, s * q.x + c * q.y);
	// Panneau face à la caméra ; la taille vient de l'échelle de l'instance.
	float sc = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * sc, INV_VIEW_MATRIX[1] * sc, INV_VIEW_MATRIX[2] * sc, MODEL_MATRIX[3]);
}

float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

// Amande (intersection de deux disques), pointue en haut et en bas : feuille.
float sd_vesica(vec2 p, float r, float d) {
	p = abs(p);
	float b = sqrt(r * r - d * d);
	return ((p.y - b) * d > p.x * b) ? length(p - vec2(0.0, b)) : length(p - vec2(-d, 0.0)) - r;
}

// Capsule à rayons inégaux : goutte (gros bout en bas, pointe en haut).
float sd_uneven_capsule(vec2 p, float r1, float r2, float h) {
	p.x = abs(p.x);
	float b = (r1 - r2) / h;
	float a = sqrt(1.0 - b * b);
	float k = dot(p, vec2(-b, a));
	if (k < 0.0) {
		return length(p) - r1;
	}
	if (k > a * h) {
		return length(p - vec2(0.0, h)) - r2;
	}
	return dot(p, vec2(a, b)) - r1;
}

// Remet une fonction implicite à l'échelle d'une distance (unités du panneau).
float as_distance(float f, float px) {
	float g = length(vec2(dFdx(f), dFdy(f)));
	return f / max(g, 1e-6) * px;
}

void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0);
	int shape = int(v_custom.y + 0.5);
	float seed = v_custom.z;
	vec3 base = COLOR.rgb;
	float px = length(vec2(dFdx(p.x), dFdy(p.x))) + 1e-5;   // unités du panneau par pixel
	float lw = min(ink_width, px * 1.1);                     // demi-épaisseur du trait : ~1 px écran, plafonnée
	float d = 1.0;            // distance signée au contour (négative à l'intérieur)
	float inner = 1e3;        // distance aux traits intérieurs (nervure, filaments, volute)
	float inner_w = lw * 0.6;
	bool inner_free = false;  // traits dessinés hors de la forme (aigrette)
	float soft_a = 0.0;       // remplissage doux sans contour (duvet, halo)
	float glow = 0.0;         // part non éclairée (étincelles)
	float fill_ink = 0.0;     // part du remplissage peinte à l'encre (graine de l'aigrette)

	if (shape == 0) {
		// Bouffée ronde et irrégulière, petit reflet et volute intérieure.
		float a = atan(p.y, p.x + 1e-5);
		float r = 0.64 + 0.075 * sin(a * 5.0 + seed * 40.0) + 0.05 * sin(a * 3.0 - seed * 23.0) + 0.025 * sin(a * 8.0 + seed * 9.0);
		d = as_distance(length(p) - r, px);
		float hl = 1.0 - smoothstep(-0.06, 0.08, length(p - vec2(-0.2, 0.24)) - 0.18);
		base = mix(base, min(base * 1.07 + 0.05, vec3(1.0)), hl);
		vec2 q = p - vec2(0.1, -0.05);
		float qa = atan(q.y, q.x + 1e-5);
		inner = (qa < 0.35 && qa > -2.2) ? abs(length(q) - 0.3) : 1e3;
		inner_w = lw * 0.45;
	} else if (shape == 1) {
		// Feuille en amande, un peu courbée, nervure centrale, nervures secondaires, pétiole.
		vec2 q = p;
		q.x += 0.13 * (q.y * q.y - 0.5);
		d = sd_vesica(q, 1.03, 0.65);
		d = min(d, sd_segment(q, vec2(0.0, -0.97), vec2(0.0, -0.72)) - lw * 0.8);
		inner = sd_segment(q, vec2(0.0, -0.75), vec2(0.0, 0.6));
		inner = min(inner, sd_segment(q, vec2(0.0, -0.3), vec2(0.21, 0.0)));
		inner = min(inner, sd_segment(q, vec2(0.0, 0.05), vec2(-0.19, 0.33)));
		base = mix(base * 0.93, min(base * 1.05 + 0.02, vec3(1.0)), step(0.0, q.x));
	} else if (shape == 2) {
		// Goutte : gros bout en bas, pointe en haut, reflet clair.
		d = sd_uneven_capsule(p - vec2(0.0, -0.34), 0.5, 0.05, 1.12);
		float hl = 1.0 - smoothstep(-0.03, 0.04, length((p - vec2(-0.17, -0.24)) / vec2(0.8, 1.35)) - 0.12);
		base = mix(base, vec3(1.0, 0.995, 0.975), hl * 0.9);
	} else if (shape == 3) {
		// Aigrette de pissenlit : graine (akène), bec, filaments en éventail, duvet clair.
		vec2 c = vec2(0.0, 0.08);
		vec2 q = p - c;
		float ang = atan(q.y, q.x + 1e-5);
		float a0 = 0.3;
		float a1 = 3.14159 - 0.3;
		float n = 8.0;
		float k = clamp(floor((clamp(ang, a0, a1) - a0) / (a1 - a0) * n + 0.5), 0.0, n);
		float ak = a0 + k / n * (a1 - a0);
		vec2 tip = vec2(cos(ak), sin(ak)) * 0.8;
		inner = min(sd_segment(q, vec2(0.0), tip), sd_segment(p, vec2(0.0, -0.6), c));
		inner_w = max(lw * 0.35, px * 0.55);
		inner_free = true;
		d = as_distance(length((p - vec2(0.0, -0.76)) / vec2(0.085, 0.17)) - 1.0, px);
		fill_ink = 0.8;
		float fan = length(q) - 0.84;
		soft_a = (1.0 - smoothstep(-0.3, 0.02, fan)) * smoothstep(-0.2, 0.15, q.y) * 0.6;
	} else if (shape == 4) {
		// Petite étoile à quatre branches aux côtés incurvés, cœur clair et halo doux.
		vec2 a = abs(p) / 0.92;
		float f = pow(a.x, 0.55) + pow(a.y, 0.55) - 1.0;
		d = as_distance(f, px);
		soft_a = (1.0 - smoothstep(0.0, 0.8, length(p))) * 0.3;
		base = mix(base, vec3(1.0, 0.99, 0.95), (1.0 - smoothstep(0.0, 0.32, length(p))) * 0.65);
		glow = 0.8;
		lw *= 0.8;
	} else {
		// Éclaboussure vue de côté : couronne évasée au bord en pointes, gouttelettes.
		float y = p.y + 0.82;
		float halfw = 0.2 + 0.48 * clamp(y / 1.15, 0.0, 1.0);
		float teeth = 0.5 + 0.5 * cos(p.x * 11.0 + seed * 6.283);
		float top = 0.78 + 0.3 * teeth * teeth;
		d = as_distance(max(max(abs(p.x) - halfw, y - top), -y), px);
		float g = min(length(p - vec2(-0.42 + seed * 0.12, 0.62)) - 0.085, length(p - vec2(0.08, 0.8 - seed * 0.1)) - 0.07);
		g = min(g, length(p - vec2(0.48, 0.52 + seed * 0.1)) - 0.06);
		d = min(d, g);
		base = mix(base, min(base * 1.06 + 0.05, vec3(1.0)), smoothstep(0.3, 1.0, y));
	}

	// Couverture de la forme, trait d'encre le long du bord, traits intérieurs.
	float cover = 1.0 - smoothstep(-px * 0.5, px * 0.5, d);
	float ink = 1.0 - smoothstep(lw - px * 0.5, lw + px * 0.5, abs(d + lw));
	float line = 1.0 - smoothstep(inner_w - px * 0.5, inner_w + px * 0.5, inner);
	if (!inner_free) {
		line *= cover;
	}
	// Particule minuscule à l'écran : le trait s'efface pour ne pas faire une tache d'encre.
	float small = smoothstep(0.12, 0.35, px);
	ink *= 1.0 - small * 0.75;
	line *= 1.0 - small;

	vec3 ink_col = mix(ink_color.rgb, ink_color.rgb * 1.6 + vec3(0.12), lumi_night * 0.35);
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 to_cam = normalize(-(INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz);
	vec3 col = lumi_shade(base, vec3(0.0, 1.0, 0.0), wp, to_cam, FRAGCOORD.xy, 0.0, 0.0);
	col = mix(col, base, glow);
	col = mix(col, mix(ink_col, base, 0.25), fill_ink * cover);
	col = mix(col, ink_col, max(ink * cover, line));
	col = lumi_fog(col, length(VERTEX));
	ALBEDO = lumi_out(col);
	ALPHA = clamp(max(max(cover, line), soft_a) * COLOR.a, 0.0, 1.0);
}
