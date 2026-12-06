// LUMI — eau dessinée : couleur selon la profondeur réelle (hauteur du terrain), lignes de
// vaguelettes, écume au bord, ronds dans l'eau quand quelque chose y tombe.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled;

#include "res://src/render/shaders/lumi_common.gdshaderinc"

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform vec4 world_rect = vec4(-64.0, -64.0, 128.0, 128.0);
uniform float water_level = 0.0;
uniform vec4 shallow_color = vec4(0.74, 0.89, 0.86, 1.0);
uniform vec4 deep_color = vec4(0.55, 0.76, 0.82, 1.0);
uniform vec4 foam_color = vec4(0.985, 0.975, 0.94, 1.0);
// Ronds dans l'eau : (x, z, âge en s, force)
uniform vec4 ripples[6];

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 uv = (wp.xz - world_rect.xy) / world_rect.zw;
	float h = texture(height_tex, uv).r;
	float depth = water_level - h;
	float d01 = clamp(depth / 1.1, 0.0, 1.0);
	vec3 col = mix(shallow_color.rgb, deep_color.rgb, d01);
	// Lignes de vaguelettes : courbes de niveau d'un bruit lent.
	float wave = lumi_noise(wp.xz * 0.5 + vec2(TIME * 0.12, TIME * 0.07));
	float wave2 = lumi_noise(wp.xz * 1.3 - vec2(TIME * 0.05, TIME * 0.11));
	float lines = 1.0 - smoothstep(0.0, 0.018, abs(wave - 0.5));
	lines *= smoothstep(0.35, 0.6, wave2);
	col = mix(col, foam_color.rgb, lines * 0.55 * (1.0 - lumi_night * 0.4));
	// Écume le long de la rive.
	float edge = 0.05 + 0.035 * sin(TIME * 1.4 + wp.x * 1.7 + wp.z * 1.3);
	float shore = 1.0 - smoothstep(edge, edge + 0.07, depth);
	col = mix(col, foam_color.rgb, shore * 0.9);
	// Ronds dans l'eau.
	for (int i = 0; i < 6; i++) {
		vec4 r = ripples[i];
		if (r.w > 0.0 && r.z >= 0.0 && r.z < 3.0) {
			float dd = distance(wp.xz, r.xy);
			for (int k = 0; k < 2; k++) {
				float radius = r.z * 0.85 - float(k) * 0.28;
				if (radius > 0.0) {
					float ring = abs(dd - radius);
					float a = (1.0 - smoothstep(0.015, 0.05, ring)) * (1.0 - r.z / 3.0) * r.w;
					col = mix(col, foam_color.rgb, clamp(a, 0.0, 1.0));
				}
			}
		}
	}
	vec3 to_cam = normalize(-(INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz);
	col = lumi_shade(col, vec3(0.0, 1.0, 0.0), wp, to_cam, FRAGCOORD.xy, 0.0, 0.0);
	col = lumi_fog(col, length(VERTEX));
	ALBEDO = lumi_out(col);
	ALPHA = mix(0.62, 0.96, smoothstep(0.02, 0.55, depth)) + shore * 0.3;
}
