shader_type spatial;
// The distant skyline: vertex-coloured silhouettes (buildings, trees, hills) with
//  * lit and dark windows on the vertical faces of anything whose vertex alpha is 1 (alpha 0 = no windows),
//  * aerial perspective: colour is pulled toward the haze colour with distance, more so near the ground,
//    so the rings read as layers receding into the weather.
// Plain spatial shader (GL Compatibility).

uniform vec3 haze_color : source_color = vec3(0.68, 0.77, 0.88);
uniform float haze_k = 0.006;        // per metre
uniform bool windows = true;       // LOW tier: no window shading
uniform float window_lit = 0.35;     // fraction of windows lit
uniform float night_boost = 0.0;     // emission strength of lit windows
uniform vec3 window_color : source_color = vec3(1.0, 0.86, 0.55);

varying vec3 wpos;
varying vec3 wnor;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnor = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec3 col = COLOR.rgb;
	float emit = 0.0;
	float side = 1.0 - smoothstep(0.2, 0.5, abs(wnor.y));
	if (windows && COLOR.a > 0.5 && side > 0.5) {
		float u = dot(wpos.xz, vec2(wnor.z, -wnor.x));
		vec2 cell = floor(vec2(u / 2.6, wpos.y / 3.4));
		vec2 f = fract(vec2(u / 2.6, wpos.y / 3.4));
		float win = step(0.18, f.x) * step(f.x, 0.82) * step(0.22, f.y) * step(f.y, 0.78);
		float lit = step(hash21(cell + 3.7), window_lit);
		vec3 glass = col * 0.45 + vec3(0.04, 0.06, 0.1);
		col = mix(col, glass, win * 0.85);
		col = mix(col, window_color * 0.8, win * lit * 0.55);
		emit = win * lit * night_boost;
	}
	float d = length(VERTEX);
	float low = 1.0 - smoothstep(0.0, 70.0, wpos.y);
	float haze = clamp((1.0 - exp(-d * haze_k)) * (0.7 + 0.3 * low), 0.0, 0.92);
	ALBEDO = mix(col, haze_color, haze);
	EMISSION = window_color * emit * (1.0 - haze);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
