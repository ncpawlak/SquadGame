shader_type spatial;
// The existing prop look (arena3d_props.gdshader: world-space grain, ground grime, wet sheen, snow on top faces)
// generalised so ANY mesh can wear it: a vertex-coloured placeholder or a textured / palette asset from a glTF.
// One pass, no overlay material (an overlay would double the draw calls). Plain spatial shader (GL Compatibility).
//
// Per-instance data (MultiMesh custom data): rgb = tint colour (linear), a = brightness (> 0 when present).
// Baked batches carry the tint in the vertex colours and leave this at zero.

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D albedo_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform bool use_tex = false;
uniform sampler2D mr_tex : repeat_enable, filter_linear_mipmap;   // glTF packed: g = roughness, b = metal
uniform bool use_mr = false;
uniform float tint_amount = 0.0;   // 1 = vertex alpha masks which parts take the instance tint
uniform float base_rough = 0.88;
uniform float metal = 0.0;
uniform float grime = 1.0;         // strength of the grain / dirt; lower it for clean stylised assets
uniform float snow = 0.0;
uniform float wet = 0.0;

varying vec3 wpos;
varying vec3 wnor;
varying vec4 inst;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnor = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	inst = INSTANCE_CUSTOM;
}

void fragment() {
	vec3 col = use_tex ? texture(albedo_tex, UV).rgb * albedo_color.rgb * COLOR.rgb : COLOR.rgb * albedo_color.rgb;
	float shade = inst.a > 0.0 ? inst.a : 1.0;
	vec3 tint = inst.a > 0.0 ? inst.rgb : vec3(1.0);
	col *= mix(vec3(1.0), tint, tint_amount * COLOR.a) * shade;
	float up = abs(wnor.y);
	float g_top = texture(noise_tex, wpos.xz * 0.55).r;
	float g_side = texture(noise_tex, vec2(wpos.x + wpos.z, wpos.y) * 0.55).r;
	float g = mix(g_side, g_top, up);
	col *= mix(1.0, 0.80 + 0.40 * g, grime);
	float side = 1.0 - smoothstep(0.35, 0.6, up);
	col *= mix(1.0, mix(mix(1.0, 0.62, grime), 1.0, smoothstep(0.0, 1.1, wpos.y)), side);
	float top = smoothstep(0.55, 0.85, wnor.y) * smoothstep(0.12, 0.3, wpos.y);
	float cover = snow * top * smoothstep(0.15, 0.45, g + 0.25);
	col = mix(col, vec3(0.80, 0.84, 0.90) * (0.92 + 0.08 * g), clamp(cover, 0.0, 1.0));
	ALBEDO = col;
	vec3 mr = use_mr ? texture(mr_tex, UV).rgb : vec3(1.0);
	ROUGHNESS = mix(base_rough * mr.g, 0.32, wet * (1.0 - cover));
	METALLIC = metal * mr.b * (1.0 - cover);
	SPECULAR = 0.25 + 0.2 * wet;
}
