// LUMI — matériau principal des objets : couleur de sommet × teinte, éclairage illustratif.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_opaque, fog_disabled;

#include "res://src/render/shaders/lumi_common.gdshaderinc"

uniform vec4 tint = vec4(1.0);
uniform float hatch_strength = 0.35;
uniform float rim_strength = 0.10;
// Couleur ajoutée sans éclairage (objets lumineux). w = intensité de base.
uniform vec4 emission = vec4(0.0);
// Lueur supplémentaire la nuit (champignons, bourgeon de Lumi...).
uniform float night_glow = 0.0;
// Balancement au vent, pondéré par l'alpha de la couleur de sommet (0 au pied, 1 au sommet).
uniform float sway = 0.0;

void vertex() {
	if (sway > 0.0) {
		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float w = COLOR.a * sway * (0.4 + lumi_wind);
		VERTEX.x += sin(TIME * 1.6 + wp.x * 0.45 + wp.z * 0.31) * w;
		VERTEX.z += cos(TIME * 1.3 + wp.z * 0.42) * w * 0.6;
	}
}

void fragment() {
	vec3 base = COLOR.rgb * tint.rgb;
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 to_cam = normalize(-(INV_VIEW_MATRIX * vec4(VERTEX, 0.0)).xyz);
	vec3 col = lumi_shade(base, n, wp, to_cam, FRAGCOORD.xy, hatch_strength, rim_strength);
	col += emission.rgb * (emission.a + night_glow * lumi_night);
	col = lumi_fog(col, length(VERTEX));
	ALBEDO = lumi_out(col);
}
