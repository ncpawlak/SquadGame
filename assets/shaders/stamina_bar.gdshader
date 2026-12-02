shader_type spatial;
render_mode unshaded, depth_test_disabled, cull_disabled, shadows_disabled;
// Thin billboard bar under a callsign: dark track, coloured fill from the left.
uniform float fill = 1.0;
uniform vec4 tint : source_color = vec4(0.13, 0.77, 0.37, 1.0);

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	float edge = min(UV.x, 1.0 - UV.x);
	vec3 col = UV.x <= fill ? tint.rgb : vec3(0.05, 0.06, 0.09);
	if (edge < 0.015 || UV.y < 0.12 || UV.y > 0.88) {
		col = vec3(0.0);
	}
	ALBEDO = col;
	ALPHA = 0.92;
}
