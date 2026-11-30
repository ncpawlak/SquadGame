// A floodlight beam for the star spotlight of the intro: an additive cone, bright where it leaves the lamp and fading
// toward the floor, soft at its silhouette so it reads as light in dust and not as a solid.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.95, 0.85, 1.0);
uniform float intensity = 1.0;
uniform float beam_height = 15.0;

varying float lh;   // 1 at the lamp, 0 at the floor

void vertex() {
	lh = clamp(VERTEX.y / beam_height + 0.5, 0.0, 1.0);
}

void fragment() {
	float facing = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float soft = pow(facing, 1.7);
	float along = pow(lh, 3.0) * smoothstep(0.0, 0.08, 1.0 - lh) * smoothstep(0.0, 0.05, lh);
	// additive: the strength goes into the colour (the blend ignores alpha on some renderers)
	float k = clamp(soft * along * intensity * 0.35, 0.0, 1.0);
	ALBEDO = tint.rgb * k;
	ALPHA = 1.0;
}
