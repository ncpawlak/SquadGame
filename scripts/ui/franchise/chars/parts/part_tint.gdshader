shader_type spatial;
render_mode cull_disabled;
// A worn SoldierPart with parts of it in the team colour. The material is shared per part (OutfitAssembler); the colour
// is a per-soldier instance uniform (GltfSoldierModel sets it), so a squad in one loadout still shares every material.
// mask_tex (tools/build_tint_masks.gd) picks what takes the colour: a shirt's solid panels and the camo's green
// specks (sleeves and trousers). There the colour is dyed into the cloth rather than painted over it: a texel becomes
// `tint * (its luminance / the tinted texels' mean luminance)^detail`, so the folds and seams baked into a near-flat panel
// are deepened (detail > 1) instead of flattened, and only `strength` of the way, so a little of the bake's own hue and
// shading shows through as it would through dye.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D mask_tex : hint_default_black, filter_linear;
uniform bool use_normal = false;
// Mean linear luminance of the tinted texels (measured by OutfitAssembler).
uniform float mean_lum = 0.15;
uniform float detail : hint_range(0.0, 3.0) = 1.5;
uniform float strength : hint_range(0.0, 1.0) = 0.85;

instance uniform vec3 tint_col : source_color = vec3(0.5);
instance uniform float tint_on = 0.0;

void fragment() {
	vec3 a = texture(albedo_tex, UV).rgb;
	float l = dot(a, vec3(0.2126, 0.7152, 0.0722));
	vec3 c = tint_col * clamp(pow(max(l / mean_lum, 0.0), detail), 0.0, 2.0);
	ALBEDO = mix(a, c, texture(mask_tex, UV).r * tint_on * strength);
	ROUGHNESS = 0.85;
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
}
