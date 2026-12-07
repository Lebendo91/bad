// LUMI — carte « papier » de l'interface : fond crème semi-transparent, grain, bord d'encre
// légèrement irrégulier, ombre douce, pointe facultative (bulle de parole).
// Tout est calculé par distance signée dans l'espace local du contrôle (pixels).
shader_type canvas_item;

uniform vec2 box_size = vec2(360.0, 200.0);
uniform float radius = 14.0;
uniform float border = 1.4;
uniform vec4 fill = vec4(0.984, 0.973, 0.945, 0.9);
uniform vec4 ink = vec4(0.357, 0.29, 0.267, 0.75);
uniform vec4 shadow = vec4(0.231, 0.18, 0.165, 0.10);
uniform float shadow_size = 8.0;
uniform vec2 shadow_offset = vec2(0.0, 2.5);
uniform float grain = 0.035;
uniform float wobble = 0.45;
uniform float pointer_on = 0.0;
uniform vec2 pointer_tip = vec2(180.0, 214.0);
uniform float pointer_half_w = 8.0;

varying vec2 v_local;

void vertex() {
	v_local = VERTEX;
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float sd_round_box(vec2 p, vec2 half_size, float r) {
	vec2 q = abs(p) - half_size + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float sd_segment(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

// Triangle (distance signée, iq).
float sd_triangle(vec2 p, vec2 p0, vec2 p1, vec2 p2) {
	vec2 e0 = p1 - p0, e1 = p2 - p1, e2 = p0 - p2;
	vec2 v0 = p - p0, v1 = p - p1, v2 = p - p2;
	vec2 pq0 = v0 - e0 * clamp(dot(v0, e0) / dot(e0, e0), 0.0, 1.0);
	vec2 pq1 = v1 - e1 * clamp(dot(v1, e1) / dot(e1, e1), 0.0, 1.0);
	vec2 pq2 = v2 - e2 * clamp(dot(v2, e2) / dot(e2, e2), 0.0, 1.0);
	float s = sign(e0.x * e2.y - e0.y * e2.x);
	vec2 d = min(min(vec2(dot(pq0, pq0), s * (v0.x * e0.y - v0.y * e0.x)),
		vec2(dot(pq1, pq1), s * (v1.x * e1.y - v1.y * e1.x))),
		vec2(dot(pq2, pq2), s * (v2.x * e2.y - v2.y * e2.x)));
	return -sqrt(d.x) * sign(d.y);
}

float smin(float a, float b, float k) {
	float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
	return mix(b, a, h) - k * h * (1.0 - h);
}

float shape(vec2 p) {
	float d = sd_round_box(p - box_size * 0.5, box_size * 0.5, radius);
	if (pointer_on > 0.5) {
		float base_y = box_size.y - 2.0;
		float bx = clamp(pointer_tip.x, radius + pointer_half_w, box_size.x - radius - pointer_half_w);
		float tri = sd_triangle(p, vec2(bx - pointer_half_w, base_y), pointer_tip, vec2(bx + pointer_half_w, base_y));
		d = smin(d, tri, 3.0);
	}
	// Trait « à la main » : très légère irrégularité basse fréquence.
	return d + (vnoise(p * 0.045) - 0.5) * wobble * 2.0;
}

vec4 over(vec4 dst, vec4 src) {
	float a = src.a + dst.a * (1.0 - src.a);
	vec3 c = (src.rgb * src.a + dst.rgb * dst.a * (1.0 - src.a)) / max(a, 1e-4);
	return vec4(c, a);
}

void fragment() {
	vec2 p = v_local;
	float d = shape(p);
	float aa = max(fwidth(d), 0.35);
	// Ombre portée douce (en dessous).
	float ds = shape(p - shadow_offset);
	float sh = shadow.a * (1.0 - smoothstep(0.0, shadow_size, ds)) * step(0.0, d);
	vec4 col = vec4(shadow.rgb, sh);
	// Fond papier : grain fin et fibres.
	float inside = 1.0 - smoothstep(-aa, aa, d);
	float g = (hash(floor(p)) - 0.5) * grain + (vnoise(p * vec2(0.08, 0.6)) - 0.5) * grain * 0.6;
	vec4 paper = vec4(fill.rgb * (1.0 + g), fill.a * inside);
	col = over(col, paper);
	// Bord d'encre.
	float line = 1.0 - smoothstep(border * 0.5 - aa, border * 0.5 + aa, abs(d + border * 0.5));
	col = over(col, vec4(ink.rgb, ink.a * line));
	COLOR = col * COLOR;
}
