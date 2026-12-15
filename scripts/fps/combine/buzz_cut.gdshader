shader_type spatial;
// A buzz cut (CombineRecruitLook): a shell over the head's scalp, COLOR.r = how much of the skin the hair covers there
// (soft at the hairline). Up close the coverage breaks into short hairs (value noise in the head's UVs, like
// beard.gdshader); with distance it fades to plain coverage so it doesn't shimmer.
render_mode blend_mix, depth_draw_always, cull_back;

uniform float density = 0.9;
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
	float cov = clamp(COLOR.r, 0.0, 1.0) * density;
	float n = 0.65 * vnoise(UV * FREQ) + 0.35 * vnoise(UV * FREQ * 2.7 + 17.0);
	float near = 1.0 - smoothstep(0.6, 1.6, length(fwidth(UV * FREQ)));
	float hairs = smoothstep(0.95 - cov, 1.1 - cov, n);
	ALPHA = mix(cov, max(hairs, cov * 0.6), near);
	float shade = mix(1.0, 0.75 + 0.5 * vnoise(UV * FREQ * 0.37 + 5.0), near);
	ALBEDO = hair_col.rgb * shade;
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
}
