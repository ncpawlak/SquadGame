shader_type spatial;
// The Mixamo soldier's baked kit, with the team colours and the player's skin tone painted over it by a mask
// (R = shirt, G = trousers, B = skin, A = armband). The cloth tint keeps the cloth's own light and dark detail (folds,
// seams, the multicam): a texel ends up `colour * its luminance / the region's mean luminance`, so the region averages to
// the kit colour. The kit colours arrive muted (GltfSoldierModel.set_outfit), so the uniform reads as fabric, not paint.
//   solid (camo 0): shirt = main, trousers = base with only a trace of the camo pattern, armband = trim
//   camo  (camo 1): the trousers' multicam re-coloured to three team tones by its own light and dark blotches
// Skin: the baked skin scaled channel by channel by `skin_ratio`, so the face's shading and features stay.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
// glTF metallic-roughness: G = roughness, B = metallic.
uniform sampler2D mr_tex : hint_default_white, filter_linear_mipmap;
uniform sampler2D mask_tex : hint_default_transparent, filter_linear_mipmap;
uniform vec3 main_col : source_color = vec3(0.45, 0.15, 0.15);
uniform vec3 second_col : source_color = vec3(0.15, 0.15, 0.17);
uniform vec3 trim_col : source_color = vec3(0.8, 0.8, 0.8);
// Linear per-channel scale from the baked skin to the player's tone (1 = as baked).
uniform vec3 skin_ratio = vec3(1.0);
// Mean linear luminance of the shirt and trouser texels (written by tools/build_mixamo_soldier.gd).
uniform vec2 mean_lum = vec2(0.11, 0.2);
// How much of the cloth's own value variation survives (0 = flat colour, 1 = full contrast): shirt, solid trousers.
uniform float detail : hint_range(0.0, 1.0) = 0.75;
uniform float solid_detail : hint_range(0.0, 1.0) = 0.3;
uniform float camo : hint_range(0.0, 1.0) = 0.0;
uniform float strength : hint_range(0.0, 1.0) = 1.0;
// No mask (the base body, whose texture is skin and grey/white underwear only): skin is any saturated texel.
uniform bool skin_by_hue = false;

float shade(float l, float mean, float d) {
	return clamp(mix(1.0, l / mean, d), 0.0, 2.5);
}

void fragment() {
	vec3 a = texture(albedo_tex, UV).rgb;
	vec4 m = texture(mask_tex, UV) * strength;
	if (skin_by_hue) {
		float hi = max(a.r, max(a.g, a.b));
		m.b = smoothstep(0.08, 0.18, (hi - min(a.r, min(a.g, a.b))) / max(hi, 1e-4));
	}
	float l = dot(a, vec3(0.2126, 0.7152, 0.0722));
	vec3 shirt = mix(main_col, trim_col, m.a) * shade(l, mean_lum.x, detail);
	vec3 legs = second_col * shade(l, mean_lum.y, solid_detail);
	if (camo > 0.001) {
		// multicam blotches: dark below ~0.75x the mean luminance (~30% of texels), light above ~1.3x (~20%), the mid tone between
		float t = l / mean_lum.y;
		vec3 dark = second_col * 0.5;
		vec3 light = main_col * 0.85;
		vec3 pat = mix(dark, second_col * 1.1, smoothstep(0.7, 0.85, t));
		pat = mix(pat, light, smoothstep(1.2, 1.35, t));
		legs = mix(legs, pat * shade(l, mean_lum.y, 0.15), camo);
	}
	vec3 skin = a * skin_ratio;
	vec3 c = mix(a, skin, m.b);
	c = mix(c, shirt, m.r);
	ALBEDO = mix(c, legs, m.g);
	vec4 mr = texture(mr_tex, UV);
	ROUGHNESS = mr.g;
	METALLIC = mr.b;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
}
