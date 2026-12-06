// LUMI — ombre portée dessinée : tache douce et légèrement irrégulière sous un objet.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, fog_disabled;

#include "res://src/render/shaders/lumi_common.gdshaderinc"

uniform float strength = 0.32;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float wob = lumi_noise(UV * 5.0) * 0.12;
	float d = length(p) + wob;
	float a = (1.0 - smoothstep(0.55, 1.0, d)) * strength * (1.0 - lumi_night * 0.5);
	float fog = smoothstep(lumi_fog_near, lumi_fog_far, length(VERTEX));
	ALBEDO = lumi_out(lumi_shadow_tint.rgb * 0.55);
	ALPHA = a * (1.0 - fog);
}
