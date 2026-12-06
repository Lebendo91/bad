// LUMI — sol peint : carte des sols (0,5 m) aux bords irréguliers, touches de pinceau,
// hachures dans l'ombre, ombres douces des grands objets (alpha de la couleur de sommet).
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, fog_disabled;

#include "res://src/render/shaders/lumi_common.gdshaderinc"

uniform sampler2D ground_tex : filter_linear, repeat_disable;
uniform vec4 world_rect = vec4(-64.0, -64.0, 128.0, 128.0);
uniform float hatch_strength = 0.22;

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Bords de zones dessinés à main levée : on tord légèrement les coordonnées.
	vec2 warp = vec2(lumi_noise(wp.xz * 1.7), lumi_noise(wp.xz * 1.7 + 31.0)) - 0.5;
	vec2 uv = (wp.xz + warp * 0.55 - world_rect.xy) / world_rect.zw;
	vec3 base = texture(ground_tex, uv).rgb;
	// Touches de pinceau : taches douces et petites marques allongées.
	float n1 = lumi_noise(wp.xz * 0.55);
	float n2 = lumi_noise(wp.xz * vec2(2.6, 0.9) + vec2(11.0, 3.0));
	float n3 = lumi_noise(wp.xz * 7.5);
	base *= 0.955 + 0.07 * n1;
	base = mix(base, base * vec3(0.94, 0.97, 0.91), smoothstep(0.62, 0.78, n2) * 0.55);
	base = mix(base, min(base * 1.045, vec3(1.0)), smoothstep(0.7, 0.85, n3) * 0.5);
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 to_cam = normalize(-(INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz);
	vec3 col = lumi_shade(base, n, wp, to_cam, FRAGCOORD.xy, hatch_strength, 0.0);
	col *= mix(lumi_shadow_tint.rgb * 0.95, vec3(1.0), COLOR.a);
	col = lumi_fog(col, length(VERTEX));
	ALBEDO = lumi_out(col);
}
