shader_type spatial;
// The Mixamo soldier's baked kit, with the team colours painted over it by a mask (R = shirt, G = trousers). The tint keeps
// the cloth's own light and dark detail (camo, folds, seams): a texel ends up `colour * its luminance / the region's mean
// luminance`, so the region averages to the kit colour and the camo pattern shows through in shades of it.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
// glTF metallic-roughness: G = roughness, B = metallic.
uniform sampler2D mr_tex : hint_default_white, filter_linear_mipmap;
uniform sampler2D mask_tex : hint_default_black, filter_linear_mipmap;
uniform vec3 main_col : source_color = vec3(0.6, 0.1, 0.1);
uniform vec3 second_col : source_color = vec3(0.15, 0.15, 0.17);
// Mean linear luminance of the shirt and trouser texels (written by tools/build_mixamo_soldier.gd).
uniform vec2 mean_lum = vec2(0.11, 0.2);
// How much of the cloth's own value variation survives (0 = flat colour, 1 = full camo contrast).
uniform float detail : hint_range(0.0, 1.0) = 0.75;
uniform float strength : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec3 a = texture(albedo_tex, UV).rgb;
	vec2 m = texture(mask_tex, UV).rg * strength;
	float l = dot(a, vec3(0.2126, 0.7152, 0.0722));
	vec3 shirt = main_col * clamp(mix(1.0, l / mean_lum.x, detail), 0.0, 2.5);
	vec3 legs = second_col * clamp(mix(1.0, l / mean_lum.y, detail), 0.0, 2.5);
	ALBEDO = mix(mix(a, shirt, m.r), legs, m.g);
	vec4 mr = texture(mr_tex, UV);
	ROUGHNESS = mr.g;
	METALLIC = mr.b;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
}
