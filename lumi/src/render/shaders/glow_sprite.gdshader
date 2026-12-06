// LUMI — petite lueur en panneau toujours face à la caméra (lucioles, étincelles).
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, fog_disabled;

#include "res://src/render/shaders/lumi_common.gdshaderinc"

uniform vec4 glow_color = vec4(1.0, 0.9, 0.55, 1.0);
uniform float intensity = 1.0;
uniform bool use_night = true;

void vertex() {
	// Panneau orienté vers la caméra, taille conservée.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float core = 1.0 - smoothstep(0.0, 0.28, d);
	float halo = (1.0 - smoothstep(0.1, 1.0, d)) * 0.45;
	float k = use_night ? mix(0.25, 1.0, lumi_night) : 1.0;
	vec3 col = glow_color.rgb * (core + halo) * intensity * k * COLOR.a;
	float fog = smoothstep(lumi_fog_near, lumi_fog_far, length(VERTEX));
	ALBEDO = lumi_out(col * (1.0 - fog));
}
