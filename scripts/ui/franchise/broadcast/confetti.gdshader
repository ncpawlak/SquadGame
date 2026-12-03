shader_type spatial;
// Confetti and streamers: every particle flips around its own random 3D axis and sways sideways as it falls, so the
// pieces catch the light instead of drifting down flat. Unshaded, with a facing-based brightness so the flipping
// reads as flashes of colour.
render_mode unshaded, cull_disabled, shadows_disabled;

uniform float flutter : hint_range(0.0, 3.0) = 1.0;   // 0 = no flipping (reduced animations)
uniform float sway = 0.45;                            // metres of sideways drift

varying float shade;

float h(float n) {
	return fract(sin(n * 127.1 + 31.7) * 43758.5453);
}

mat3 rot_axis(vec3 x, float a) {
	float s = sin(a);
	float c = cos(a);
	float t = 1.0 - c;
	return mat3(
		vec3(t * x.x * x.x + c, t * x.x * x.y + s * x.z, t * x.x * x.z - s * x.y),
		vec3(t * x.x * x.y - s * x.z, t * x.y * x.y + c, t * x.y * x.z + s * x.x),
		vec3(t * x.x * x.z + s * x.y, t * x.y * x.z - s * x.x, t * x.z * x.z + c));
}

void vertex() {
	float seed = float(INSTANCE_ID);
	vec3 axis = normalize(vec3(h(seed) - 0.5, h(seed + 1.0) - 0.5, h(seed + 2.0) - 0.5) + vec3(0.001));
	float speed = 2.5 + 6.0 * h(seed + 3.0);
	float ang = (TIME * speed + h(seed + 4.0) * 6.2831) * flutter;
	mat3 r = rot_axis(axis, ang);
	VERTEX = r * VERTEX;
	vec3 n = r * vec3(0.0, 1.0, 0.0);
	// brightness from how face-on the piece is to a fixed key light direction (world-ish: the particle is unrotated)
	shade = 0.75 + 0.7 * abs(dot(n, normalize(vec3(0.35, 0.85, -0.4))));
	// sideways sway in world space, converted back to the particle's local space
	float w = TIME * (1.2 + 1.6 * h(seed + 5.0)) + h(seed + 6.0) * 6.2831;
	vec3 drift = vec3(sin(w), 0.0, cos(w * 0.8)) * sway;
	VERTEX += inverse(mat3(MODEL_MATRIX)) * drift;
}

void fragment() {
	ALBEDO = COLOR.rgb * shade;
}
