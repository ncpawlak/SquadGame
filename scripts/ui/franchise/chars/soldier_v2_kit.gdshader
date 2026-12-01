// Material of the redesigned soldier: the same vertex-colour scheme as soldier_kit.gdshader (RGB = baked colour x ambient
// occlusion, ALPHA = material id) plus an optional procedural CAMO drawn in the team's three colours. Camo covers the
// fabric parts (jacket and sleeves = main, trousers = base layer); helmet, pads, boots, plate carrier and gear stay solid.
// The pattern is evaluated in each part's own space, so it never swims when a limb moves.
shader_type spatial;

uniform vec4 main_col : source_color = vec4(1.0);
uniform vec4 trim_col : source_color = vec4(1.0);
uniform vec4 vest_col : source_color = vec4(0.6);
uniform vec4 leg_col : source_color = vec4(0.2);
uniform vec4 boot_col : source_color = vec4(0.1);
uniform vec4 base_col : source_color = vec4(0.2);
uniform float leg_rough = 1.0;
uniform float fade = 1.0;
uniform float camo : hint_range(0.0, 1.0) = 0.0;     // 0 solid kit, 1 camouflage
uniform float camo_scale = 22.0;                     // grid cells per metre (about 4.5 cm)
uniform float camo_trim = 0.3;                       // how much of the pattern is trim colour (0..0.5)

varying vec3 lp;

float hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i + vec3(0, 0, 0)), hash(i + vec3(1, 0, 0)), f.x),
			mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
			mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	lp = VERTEX;
}

void fragment() {
	if (fade < 0.999) {
		float h = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		if (fade < h) {
			discard;
		}
	}
	int id = int(COLOR.a * 10.0 + 0.5);
	vec3 tint = vec3(1.0);
	float rough = 0.85;
	float metal = 0.0;
	if (id == 1) {
		tint = main_col.rgb;
		rough = 0.9;
	} else if (id == 2) {
		tint = trim_col.rgb;
		rough = 0.88;
	} else if (id == 3) {
		tint = leg_col.rgb;
		rough = leg_rough;
	} else if (id == 4) {
		tint = boot_col.rgb;
		rough = leg_rough;
	} else if (id == 5) {
		tint = vest_col.rgb;
		rough = 0.92;
	} else if (id == 7) {
		tint = base_col.rgb;
		rough = 0.9;
	} else if (id == 6) {
		rough = 0.22;
		metal = 0.6;
	}
	if (camo > 0.001 && (id == 1 || id == 3)) {
		// digital camo: the part-space position is snapped to a grid of small square cells, rotated a little so the edges are
		// angular, and two cell sizes of hashed noise are cut into three flat tones (base, main, trim) - pixel blotches, not spots
		vec3 q = lp * camo_scale;
		q.xz = mat2(vec2(0.92, 0.39), vec2(-0.39, 0.92)) * q.xz;
		q.xy = mat2(vec2(0.95, -0.3), vec2(0.3, 0.95)) * q.xy;
		float big = hash(floor(q * 0.5) + vec3(float(id) * 3.7, 1.3, 0.0));
		float small = hash(floor(q) + vec3(5.1, float(id) * 1.9, 2.7));
		float n = big * 0.6 + small * 0.4;
		vec3 base = (id == 3) ? leg_col.rgb : base_col.rgb;
		vec3 pat = main_col.rgb;
		if (n < 0.36) {
			pat = base;
		} else if (n > 0.78 - camo_trim * 0.3) {
			pat = trim_col.rgb;
		}
		tint = mix(tint, pat, camo);
	}
	ALBEDO = COLOR.rgb * tint;
	ROUGHNESS = rough;
	METALLIC = metal;
}
