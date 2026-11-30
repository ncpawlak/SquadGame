shader_type spatial;
// The field floor: procedural asphalt / concrete / turf / sand, plus the weather patches (puddles or
// snow) read from the same 1 m grid the sim uses (patch_tex: one texel per cell, R = depth).
// World x,z are metres, so everything is in sim units.

uniform int surface = 1;             // 0 asphalt, 1 concrete, 2 turf, 3 sand
uniform vec3 base_col : source_color = vec3(0.5);
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D patch_tex : repeat_disable, filter_linear;
uniform int weather = 0;
uniform int level = 1;               // weather level: 1 light, 2 inclement             // 0 clear, 1 rain, 2 snow
uniform float wetness = 0.0;         // whole-floor damp look in rain
uniform vec2 half_size = vec2(48.0, 30.0);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p = wpos.xz;
	float big = texture(noise_tex, p * 0.018).r;
	float mid = texture(noise_tex, p * 0.12).r;
	float fine = texture(noise_tex, p * 1.3).r;
	vec3 col = base_col;
	float rough = 0.9;
	if (surface == 0) {
		// Asphalt: speckle, big patched areas, hairline cracks.
		col *= 0.78 + 0.34 * fine;
		col *= 0.85 + 0.3 * big;
		float crack = 1.0 - smoothstep(0.0, 0.012, abs(mid - 0.5));
		col *= 1.0 - 0.45 * crack;
		float patch_a = smoothstep(0.62, 0.66, big);
		col = mix(col, col * 0.7, patch_a);
		rough = 0.85;
	} else if (surface == 1) {
		// Concrete slabs with expansion joints every 6 m and a per-slab tone.
		vec2 cell = floor(p / 6.0);
		vec2 f = fract(p / 6.0);
		float tone = hash21(cell);
		col *= 0.88 + 0.16 * tone;
		col *= 0.88 + 0.24 * fine * (0.6 + 0.4 * mid);
		col *= 0.9 + 0.2 * big;
		vec2 e = min(f, 1.0 - f) * 6.0;
		float joint = 1.0 - smoothstep(0.02, 0.07, min(e.x, e.y));
		col *= 1.0 - 0.5 * joint;
		rough = 0.8;
	} else if (surface == 2) {
		// Mown turf: 3 m stripes along x, blade-level noise, worn patches.
		float stripe = mod(floor(p.x / 3.0), 2.0);
		col *= 0.92 + 0.14 * stripe;
		col *= 0.78 + 0.4 * fine;
		col *= 0.9 + 0.2 * mid;
		col = mix(col, vec3(0.34, 0.27, 0.15) * 0.55, smoothstep(0.66, 0.72, big) * 0.5);
		rough = 0.95;
	} else {
		// Sand: ripples, grain, slightly damp hollows.
		float rip = sin((p.x * 0.7 + p.y * 2.4) * 1.6 + big * 14.0);
		col *= 0.93 + 0.05 * rip;
		col *= 0.88 + 0.22 * fine;
		col *= 0.92 + 0.14 * mid;
		rough = 1.0;
	}

	// Damp floor in rain.
	col *= 1.0 - 0.12 * wetness;
	rough = mix(rough, 0.45, wetness * (surface == 3 ? 0.3 : 0.7));

	float spec = 0.35;
	float depth = texture(patch_tex, (p + half_size) / (half_size * 2.0)).r;
	if (weather != 0 && depth > 0.0) {
		// The patch texture is one texel per sim cell (>= 0.3 inside a patch), bilinear-smoothed, so 0.15 is the
		// cell boundary: the drawn edge sits exactly where the sim stops slowing soldiers.
		float edge = smoothstep(0.10, 0.20, depth + (fine - 0.5) * 0.05);
		float inner = smoothstep(0.30, 0.75, depth);
		float heavy = level >= 2 ? 1.0 : 0.0;
		if (weather == 1) {
			// Puddles: near-black glossy water, a lighter damp rim, a sky-coloured fresnel sheen and ripples.
			vec3 water = vec3(0.012, 0.03, 0.06) * (1.0 - 0.3 * heavy);
			vec3 rim = col * 0.5;
			vec3 wcol = mix(rim, water, smoothstep(0.0, 1.0, inner * 0.8 + 0.2 + 0.25 * heavy));
			col = mix(col, wcol, edge);
			rough = mix(rough, 0.02, edge);
			spec = mix(spec, 1.0, edge);
			vec2 g = p * 1.1;
			vec2 cell = floor(g);
			vec2 f = fract(g) - 0.5;
			float h = hash21(cell);
			float t = fract(TIME * (0.7 + 0.4 * heavy) + h);
			float r = t * 0.5;
			float ring = smoothstep(0.07, 0.0, abs(length(f) - r)) * (1.0 - t) * step(h, 0.55 + 0.4 * heavy);
			float sheen = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
			float lip = smoothstep(0.10, 0.20, depth) - smoothstep(0.20, 0.34, depth);  // bright wet edge around each puddle
			EMISSION = edge * (vec3(0.20, 0.30, 0.42) * (0.3 + 0.9 * sheen) + vec3(0.8, 0.9, 1.0) * ring * 0.55) * (1.0 + 0.3 * heavy)
				+ vec3(0.35, 0.5, 0.65) * lip * (0.8 + 0.4 * heavy);
		} else {
			// Snow: bright slush or drift with a grey wet edge; light is thin and patchy, inclement is solid.
			float body = mix(0.78, 1.0, heavy);
			vec3 snow = vec3(0.92, 0.95, 1.0) * (0.93 + 0.07 * fine);
			vec3 slush = vec3(0.50, 0.55, 0.62);
			float lip = smoothstep(0.10, 0.22, depth) - smoothstep(0.22, 0.42, depth);
			vec3 scol = mix(snow, slush, lip * 0.8);
			scol += 0.05 * (hash21(floor(p * 9.0)) - 0.5);
			col = mix(col, scol, edge * body);
			rough = mix(rough, 0.95, edge);
			EMISSION = edge * snow * 0.10 * (1.0 + heavy);
		}
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
}
