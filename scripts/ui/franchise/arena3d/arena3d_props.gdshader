shader_type spatial;
// Vertex-coloured props with a bit of world-space grain, ground grime, wet sheen and snow on top faces.
// Plain spatial shader: works in the GL Compatibility renderer.

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform float snow = 0.0;
uniform float wet = 0.0;

varying vec3 wpos;
varying vec3 wnor;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnor = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 col = COLOR.rgb;
	float up = abs(wnor.y);
	float g_top = texture(noise_tex, wpos.xz * 0.55).r;
	float g_side = texture(noise_tex, vec2(wpos.x + wpos.z, wpos.y) * 0.55).r;
	float g = mix(g_side, g_top, up);
	col *= 0.80 + 0.40 * g;
	// Grime and dirt creeping up the lower part of vertical faces.
	float side = 1.0 - smoothstep(0.35, 0.6, up);
	col *= mix(1.0, mix(0.62, 1.0, smoothstep(0.0, 1.1, wpos.y)), side);
	// Snow settles on upward faces above the floor.
	float top = smoothstep(0.55, 0.85, wnor.y) * smoothstep(0.12, 0.3, wpos.y);
	float cover = snow * top * smoothstep(0.15, 0.45, g + 0.25);
	col = mix(col, vec3(0.80, 0.84, 0.90) * (0.92 + 0.08 * g), clamp(cover, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = mix(0.88, 0.32, wet * (1.0 - cover));
	SPECULAR = 0.25 + 0.2 * wet;
}
