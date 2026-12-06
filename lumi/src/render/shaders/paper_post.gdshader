// LUMI — post-traitement « papier » : grain, fibres, vignette crème, couleurs adoucies.
// Appliqué au monde 3D uniquement (l'interface est dessinée au-dessus).
shader_type canvas_item;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D paper_tex : repeat_enable, filter_linear;
uniform float grain = 0.75;
uniform float vignette = 0.35;
uniform vec4 paper_tint = vec4(0.985, 0.965, 0.92, 1.0);
uniform float softness = 0.12;
uniform float night = 0.0;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 col = texture(screen_tex, uv).rgb;
	// Légère désaturation et remontée des noirs vers un brun chaud (pigment sur papier).
	float l = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(col, vec3(l), softness * 0.5);
	col = mix(vec3(0.27, 0.22, 0.21), vec3(1.0), col);
	// Grain du papier (texture de bruit sans raccord).
	vec2 px = uv / SCREEN_PIXEL_SIZE;
	float p = texture(paper_tex, px / 512.0).r;
	float fibre = texture(paper_tex, px / vec2(1400.0, 160.0) + vec2(0.37, 0.11)).r;
	float paper = (p - 0.5) * 0.09 + (fibre - 0.5) * 0.035;
	col *= 1.0 + paper * grain;
	// Vignette vers la couleur du papier (ou un indigo doux la nuit).
	vec2 c = uv - 0.5;
	float v = smoothstep(0.35, 0.95, length(c * vec2(1.15, 1.0)));
	vec3 edge = mix(paper_tint.rgb, vec3(0.16, 0.17, 0.27), night);
	col = mix(col, edge, v * vignette);
	COLOR = vec4(col, 1.0);
}
