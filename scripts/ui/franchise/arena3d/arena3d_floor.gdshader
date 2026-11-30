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
uniform float start_x = 35.0;       // |x| where each start zone begins
uniform bool low_quality = false;
uniform sampler2D paint_tex : filter_nearest, repeat_disable;   // FloorPaint mask: R material, G coverage, B plank dir, A tone
uniform bool has_paint = false;
uniform sampler2D psl_tex : filter_linear_mipmap, repeat_disable;   // league emblem painted at the centre of the field
uniform bool has_psl = false;
uniform bool psl_flip = false;       // far-side camera: turn the emblem upright for it
uniform float psl_size = 15.0;    // LOW tier: skips the finest grit sample

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Anti-aliased line of width w centred on d = 0.
float line_mask(float d, float w) {
	float aa = max(fwidth(d), 0.002);
	return 1.0 - smoothstep(w * 0.5 - aa, w * 0.5 + aa, abs(d));
}

void fragment() {
	vec2 p = wpos.xz;
	float big = texture(noise_tex, p * 0.018).r;
	float mid = texture(noise_tex, p * 0.12).r;
	float fine = texture(noise_tex, p * 1.3).r;
	float grit = low_quality ? 0.5 : texture(noise_tex, p * 4.1 + 17.0).r;
	vec3 col = base_col;
	float rough = 0.9;
	vec3 paint_col = vec3(0.93, 0.93, 0.9);
	if (surface == 0) {
		// Asphalt: aggregate speckle, oil stains, sealed repair patches, tar seams every 5 m, hairline cracks.
		col *= 0.8 + 0.26 * fine + 0.18 * (grit - 0.5);
		col *= 0.86 + 0.3 * big;
		float crack = 1.0 - smoothstep(0.0, 0.012, abs(mid - 0.5));
		col *= 1.0 - 0.45 * crack;
		col = mix(col, col * 0.62, smoothstep(0.62, 0.7, big));
		vec2 cell = floor(p / vec2(7.0, 5.0));
		float seal = step(0.86, hash21(cell + 11.0));
		col = mix(col, col * 0.72, seal);
		float seam = line_mask(abs(mod(p.y + 2.5, 5.0) - 2.5), 0.07) * 0.5 + line_mask(abs(mod(p.x + 3.5, 7.0) - 3.5), 0.05) * 0.3;
		col *= 1.0 - 0.38 * seam;
		rough = 0.85;
		paint_col = vec3(0.92, 0.92, 0.86);
	} else if (surface == 1) {
		// Concrete slabs every 6 m: per-slab tone, stains, chipped joints with a pale lip, hairline cracks.
		vec2 cell = floor(p / 6.0);
		vec2 f = fract(p / 6.0);
		float tone = hash21(cell);
		col *= 0.86 + 0.18 * tone;
		col *= 0.88 + 0.22 * fine * (0.6 + 0.4 * mid) + 0.1 * (grit - 0.5);
		col *= 0.88 + 0.24 * big;
		col = mix(col, col * vec3(0.8, 0.78, 0.74), smoothstep(0.58, 0.68, big) * 0.6);
		vec2 e = min(f, 1.0 - f) * 6.0;
		float edge_d = min(e.x, e.y);
		float joint = 1.0 - smoothstep(0.02, 0.08, edge_d);
		float lip = smoothstep(0.06, 0.14, edge_d) - smoothstep(0.14, 0.32, edge_d);
		col *= 1.0 - 0.55 * joint;
		col *= 1.0 + 0.07 * lip;
		float crack = 1.0 - smoothstep(0.0, 0.01, abs(mid - 0.46));
		col *= 1.0 - 0.3 * crack * step(0.4, tone);
		rough = 0.8;
		paint_col = vec3(0.96, 0.86, 0.22);
	} else if (surface == 2) {
		// Mown turf: 3 m stripes along x, blade-level noise, worn dirt, a lighter blade-tip sheen on the bright stripes.
		float stripe = mod(floor(p.x / 3.0), 2.0);
		float blade = 0.7 + 0.5 * fine;
		col *= mix(0.86, 1.1, stripe);
		col *= blade * (0.9 + 0.2 * (grit - 0.5) + 0.1);
		col *= 0.9 + 0.2 * mid;
		col = mix(col, vec3(0.38, 0.29, 0.16) * 0.6, smoothstep(0.7, 0.76, big) * 0.3);
		col += vec3(0.04, 0.06, 0.01) * stripe * fine;
		rough = 0.95;
		paint_col = vec3(0.95, 0.96, 0.92);
	} else {
		// Sand: rippled dunes, sparkly grain, damp hollows.
		float warp = big * 14.0 + mid * 3.0;
		float rip = sin((p.x * 0.7 + p.y * 2.4) * 1.6 + warp);
		float rip2 = sin((p.x * 1.9 - p.y * 1.1) * 2.3 + warp * 1.7);
		col *= 0.93 + 0.07 * rip + 0.03 * rip2;
		col *= 0.88 + 0.2 * fine + 0.08 * (grit - 0.5);
		col *= 0.92 + 0.14 * mid;
		col = mix(col, col * vec3(0.82, 0.76, 0.68), smoothstep(0.6, 0.7, big) * 0.5);
		col += vec3(0.05, 0.045, 0.03) * smoothstep(0.82, 0.95, grit);
		rough = 1.0;
		paint_col = vec3(0.97, 0.95, 0.9);
	}

	// Floor paint (dirt, grass, boards, water, pad decals from FloorPaint): one nearest-filtered mask texel per 0.5 m cell,
	// so the edges step chunkily; thin cells are dithered at 0.25 m. Colour detail comes from the noise, not a flat fill.
	int dirt_here = 0;
	if (has_paint) {
		vec2 puv = (p + half_size) / (half_size * 2.0);
		vec4 pt = texture(paint_tex, puv);
		int pid = int(pt.r * 255.0 + 0.5);
		dirt_here = pid;
		if (pid > 0 && puv.x > 0.0 && puv.x < 1.0 && puv.y > 0.0 && puv.y < 1.0) {
			float pc = pt.g;
			float a = pc > 0.97 ? 1.0 : step(hash21(floor(p * 4.0) + 5.3), pc * 1.1);
			vec3 dcol = col;
			float dr = rough;
			float wet_d = wetness;
			if (pid == 1) {
				// Dirt: browns, darker flecks, small stones, tyre-track streaks along x. Wet dirt goes dark and muddy.
				dcol = mix(vec3(0.40, 0.29, 0.18), vec3(0.53, 0.40, 0.26), mid);
				dcol *= (0.8 + 0.32 * big + 0.14 * (pt.a - 0.5)) * (0.84 + 0.3 * fine);
				dcol *= 1.0 - 0.45 * step(0.8, grit);
				float stone = step(0.985, hash21(floor(p * 7.0) + 2.0));
				dcol = mix(dcol, vec3(0.58, 0.56, 0.52), stone * 0.6);
				if (!low_quality) {
					float trk = texture(noise_tex, vec2(p.x * 0.05, p.y * 0.9)).r;
					dcol *= 1.0 - 0.15 * smoothstep(0.55, 0.62, trk) * (1.0 - smoothstep(0.62, 0.7, trk));
				}
				dcol *= 1.0 - 0.42 * wet_d;
				dr = mix(0.96, 0.35, wet_d);
			} else if (pid == 2) {
				// Grass: darker and lighter blades, dark clumps.
				float blade = texture(noise_tex, vec2(p.x * 2.4, p.y * 0.4)).r;
				dcol = mix(vec3(0.14, 0.33, 0.12), vec3(0.3, 0.55, 0.2), 0.55 * fine + 0.45 * blade);
				dcol *= (0.8 + 0.3 * mid) * (1.0 - 0.3 * step(0.82, grit));
				dcol *= 1.0 - 0.25 * wet_d;
				dr = 0.95;
			} else if (pid == 3) {
				// Boards: planks 0.32 m wide with dark gaps, staggered butt joints, a tone per plank.
				bool az = pt.b > 0.5;
				float across = az ? p.x : p.y;
				float along = az ? p.y : p.x;
				float pl = floor(across / 0.32);
				float pf = fract(across / 0.32);
				float ptone = hash21(vec2(pl, 3.1) + pt.a * 7.0);
				vec3 wood = mix(vec3(0.42, 0.3, 0.19), vec3(0.62, 0.47, 0.3), ptone);
				if (!low_quality) {
					wood *= 0.88 + 0.22 * texture(noise_tex, vec2(along * 0.5, across * 4.0)).r;
				}
				float jt = fract((along + hash21(vec2(pl, 9.0)) * 2.4) / 2.4);
				float gap = max(1.0 - smoothstep(0.06, 0.11, pf), 1.0 - smoothstep(0.012, 0.03, jt));
				dcol = mix(wood, vec3(0.07, 0.05, 0.04), gap * 0.85);
				dcol *= 1.0 - 0.3 * wet_d;
				dr = mix(0.8, 0.45, wet_d);
			} else if (pid == 4) {
				// Water: translucent look (the floor shows through), animated ripples, a foam edge on the thin shore cells.
				vec3 wc = mix(vec3(0.1, 0.32, 0.45), vec3(0.2, 0.5, 0.62), mid);
				float rp = sin((p.x * 1.3 + p.y * 0.9) * 3.0 + TIME * 0.9 + mid * 8.0) * sin((p.y * 1.4 - p.x * 0.7) * 2.6 - TIME * 0.7);
				float shore = 1.0 - smoothstep(0.5, 0.95, pc);
				dcol = mix(col * 0.6, wc, 0.7 - 0.25 * shore) + 0.1 * smoothstep(0.55, 0.9, rp);
				dcol = mix(dcol, vec3(0.9, 0.95, 0.97), shore * (0.55 + 0.4 * step(0.4, fine)));
				dr = 0.08;
			} else {
				// Pad (5) and warm interior floor (6): clean slab with faint seams.
				dcol = (pid == 6 ? vec3(0.62, 0.52, 0.4) : vec3(0.56, 0.56, 0.58)) * (0.95 + 0.1 * mid);
				dcol *= 1.0 - 0.12 * line_mask(min(abs(mod(p.x + 0.75, 1.5) - 0.75), abs(mod(p.y + 0.75, 1.5) - 0.75)), 0.05);
				dr = 0.7;
			}
			col = mix(col, dcol, a * 0.96);
			rough = mix(rough, dr, a);
		}
	}

	// League emblem at the centre, painted on the surface: crisp paint on turf, concrete and asphalt, pressed into sand and
	// worn into dirt. It is part of the floor, so the hill ring, zone tints, rings and props all draw over it, and snow
	// patches and puddles (below) cover it like any other marking. One extra texture sample, LOW included.
	if (has_psl) {
		vec2 lq = p / psl_size + 0.5;
		if (psl_flip) {
			lq = 1.0 - lq;
		}
		if (lq.x > 0.0 && lq.x < 1.0 && lq.y > 0.0 && lq.y < 1.0) {
			vec4 lg = texture(psl_tex, lq);
			float lum = dot(lg.rgb, vec3(0.3, 0.59, 0.11));
			float wear = smoothstep(0.1, 0.5, 0.6 * fine + 0.4 * grit + 0.25 * (mid - 0.5));
			float la = lg.a;
			if (surface == 3 && dirt_here != 1) {
				// Pressed into the sand: a darker footprint of the shape, lighter at its bright parts.
				float k = 0.6 * la * (0.6 + 0.4 * wear);
				col = mix(col, col * (0.4 + 0.8 * lum), k);
			} else {
				vec3 paint = mix(vec3(lum), lg.rgb, 0.8) * 0.95;
				col = mix(col, paint, la * (dirt_here == 1 ? 0.7 : 0.92) * (dirt_here == 1 ? 0.45 + 0.55 * wear : 0.75 + 0.25 * wear));
			}
			rough = mix(rough, 0.7, la * 0.5);
		}
	}

	// Painted markings: boundary line 0.6 m inside the hoarding, 6 m tick marks, and a chevron band inside each start
	// zone. Worn and chipped by the noise; snow and puddles below cover them like everything else.
	vec2 q = abs(p);
	float bx = half_size.x - 0.6;
	float bz = half_size.y - 0.6;
	float border = max(line_mask(q.x - bx, 0.22) * step(q.y, bz + 0.12), line_mask(q.y - bz, 0.22) * step(q.x, bx + 0.12));
	float tick_x = line_mask(abs(mod(p.x + 3.0, 6.0) - 3.0), 0.14) * step(bz - 1.2, q.y) * step(q.y, bz - 0.2);
	float tick_z = line_mask(abs(mod(p.y + 3.0, 6.0) - 3.0), 0.14) * step(bx - 1.2, q.x) * step(q.x, bx - 0.2);
	float zx = q.x - start_x;
	float band = step(0.45, zx) * step(zx, 1.65) * step(q.y, bz - 0.3);
	float chev = band * step(0.5, fract((zx + q.y) * 0.55)) * 0.55;
	float paint = clamp(max(max(border, tick_x * 0.85), max(tick_z * 0.85, chev)), 0.0, 1.0);
	float wear = 0.5 + 0.5 * smoothstep(0.2, 0.55, 0.65 * fine + 0.35 * grit);
	col = mix(col, paint_col, paint * 0.9 * wear);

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
