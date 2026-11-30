shader_type spatial;
render_mode cull_disabled;
// Small signs and flags held in the crowd: one MultiMesh, one atlas (VenueSigns). Per instance: INSTANCE_CUSTOM.xy = the
// cell's uv origin in the atlas, COLOR = tint (white for signs, a team colour for flags on the plain white cell).
// Mesh vertex colour alpha 0 marks the stick. Held signs sway from the hand, with a phase from the instance position.

uniform sampler2D atlas : source_color, filter_linear_mipmap;
uniform vec2 cell = vec2(0.0625, 0.03125);   // cell size in uv
uniform float sway = 1.0;

varying vec2 suv;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float h = fract(sin(dot(wp.xz, vec2(12.9898, 78.233))) * 43758.5453);
	float ph = h * 30.0 + TIME * (2.2 + h * 2.0);
	float k = max(VERTEX.y, 0.0);
	VERTEX.x += sin(ph) * 0.1 * k * sway;
	VERTEX.z += cos(ph * 0.7) * 0.04 * k * sway;
	suv = INSTANCE_CUSTOM.xy + UV * cell;
}

void fragment() {
	if (COLOR.a < 0.5) {
		ALBEDO = vec3(0.2, 0.14, 0.09);
	} else {
		ALBEDO = texture(atlas, suv).rgb * COLOR.rgb;
	}
	ROUGHNESS = 0.9;
}
