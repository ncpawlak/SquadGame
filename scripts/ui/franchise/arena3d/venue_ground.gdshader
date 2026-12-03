shader_type spatial;
// Ground beyond the field: a flat surface-coloured plane with world-space grain that fades into the weather haze with
// distance, so the horizon never shows a hard edge between ground and sky.

uniform vec3 ground_col : source_color = vec3(0.3, 0.3, 0.3);
uniform vec3 haze_color : source_color = vec3(0.68, 0.77, 0.88);
uniform float haze_k = 0.0045;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform float grain = 0.25;
uniform float patchiness = 0.3;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float big = texture(noise_tex, wpos.xz * 0.006).r;
	float mid = texture(noise_tex, wpos.xz * 0.05).r;
	float fine = texture(noise_tex, wpos.xz * 0.6).r;
	vec3 col = ground_col * (1.0 - grain * 0.5 + grain * mix(fine, mid, 0.5));
	col = mix(col, col * vec3(1.15, 1.05, 0.8), smoothstep(0.45, 0.7, big) * patchiness);
	float d = length(VERTEX);
	float haze = clamp(1.0 - exp(-d * haze_k), 0.0, 0.95);
	ALBEDO = mix(col, haze_color, haze);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
