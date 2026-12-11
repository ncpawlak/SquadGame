shader_type spatial;
// Facial hair (tools/fit_facial_hair.gd): a shell over the head's beard area, drawn as hair colour where the style's
// mask channel says so. Each head has its own mask (its UVs); `chan` picks the style's channel and `density` how much
// of the skin it covers (stubble is sparse). Up close the coverage breaks into hairs/dots (value noise in UV space);
// with distance that fades to the plain mask so it doesn't shimmer.
render_mode blend_mix, depth_draw_always, cull_back;

uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform vec3 chan = vec3(1.0, 0.0, 0.0);
uniform float density = 1.0;
instance uniform vec4 hair_col : source_color = vec4(0.231, 0.149, 0.094, 1.0);

const float FREQ = 900.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	float m = clamp(dot(texture(mask_tex, UV).rgb, chan), 0.0, 1.0);
	float cov = m * density;
	float n = 0.65 * vnoise(UV * FREQ) + 0.35 * vnoise(UV * FREQ * 2.7 + 17.0);
	float near = 1.0 - smoothstep(0.6, 1.6, length(fwidth(UV * FREQ)));
	float hairs = smoothstep(0.95 - cov, 1.1 - cov, n);
	ALPHA = mix(cov, hairs * (0.55 + 0.45 * density), near);
	float shade = mix(1.0, 0.75 + 0.5 * vnoise(UV * FREQ * 0.37 + 5.0), near);
	ALBEDO = hair_col.rgb * (1.2 - 0.4 * m) * shade;
	ROUGHNESS = 0.9;
	SPECULAR = 0.2;
}
