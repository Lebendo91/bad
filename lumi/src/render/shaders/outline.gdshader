// LUMI — contour « dessiné » par coque inversée : épaisseur irrégulière, légère ébullition
// du trait (le bruit change 7 fois par seconde), finesse croissante avec la distance.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, fog_disabled;

#include "res://src/render/shaders/lumi_common.gdshaderinc"

uniform float width = 1.0;
uniform vec4 line_color = vec4(0.357, 0.29, 0.267, 1.0);
uniform float sway = 0.0;
uniform float boil = 1.0;

void vertex() {
	if (sway > 0.0) {
		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float w = COLOR.a * sway * (0.4 + lumi_wind);
		VERTEX.x += sin(TIME * 1.6 + wp.x * 0.45 + wp.z * 0.31) * w;
		VERTEX.z += cos(TIME * 1.3 + wp.z * 0.42) * w * 0.6;
	}
	float frame = floor(TIME * 7.0) * boil;
	vec3 p = VERTEX * 11.0 + vec3(frame * 1.731, frame * 0.917, frame * 2.113);
	float n = lumi_noise(p.xy + p.z * 0.37);
	float w = width * 0.0034 * (0.45 + 1.1 * n);
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec3 vn = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
	float depth = max(-vp.z, 0.2);
	vp.xyz += vn * w * pow(depth, 0.72);
	// Recul léger pour éviter que le trait ne traverse les surfaces voisines.
	vp.z -= 0.002 * depth;
	POSITION = PROJECTION_MATRIX * vp;
}

void fragment() {
	vec3 col = mix(line_color.rgb, line_color.rgb * 1.6 + vec3(0.12), lumi_night * 0.35);
	col = lumi_fog(col, length(VERTEX));
	ALBEDO = lumi_out(col);
}
