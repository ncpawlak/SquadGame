shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, fog_disabled;
// Additive soft glows: floodlight pools on the floor and the haze around each lamp bank. UV runs 0..1 over the quad; the
// falloff is a smooth radial curve; vertex colour is the warm light colour and its alpha the per-quad strength.

uniform float falloff = 1.8;
uniform float strength = 1.0;      // weather / night multiplier

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = clamp(1.0 - length(q), 0.0, 1.0);
	float f = pow(r, falloff);
	ALBEDO = COLOR.rgb * f * COLOR.a * strength;
	ALPHA = 1.0;
}
