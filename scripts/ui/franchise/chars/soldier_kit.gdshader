// One material for a whole soldier: vertex colour RGB is baked colour x ambient occlusion, vertex colour ALPHA is the
// material id (see soldier_mesh_kit.gd). Ids pick the kit colour, so the two-colour outfit, wet / snowy trousers and
// boots are plain uniforms and every mesh part shares one draw state.
shader_type spatial;

uniform vec4 main_col : source_color = vec4(1.0);
uniform vec4 trim_col : source_color = vec4(1.0);
uniform vec4 vest_col : source_color = vec4(0.6);
uniform vec4 leg_col : source_color = vec4(0.2);
uniform vec4 boot_col : source_color = vec4(0.1);
uniform vec4 base_col : source_color = vec4(0.2);
uniform float leg_rough = 1.0;
uniform float fade = 1.0;    // dead bodies dissolve out with a screen-door dither (no transparency pass, no sorting)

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
	ALBEDO = COLOR.rgb * tint;
	ROUGHNESS = rough;
	METALLIC = metal;
}
