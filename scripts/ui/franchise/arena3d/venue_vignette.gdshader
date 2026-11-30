shader_type canvas_item;
render_mode blend_mul;
// Soft vignette over the 3D picture only (the HUD lives outside the 3D viewport and is never dimmed). Multiplies the
// corners toward a cool shadow tint; the centre two thirds of the frame are untouched.

uniform float strength = 0.24;
uniform float radius = 0.72;
uniform vec3 shade : source_color = vec3(0.55, 0.58, 0.68);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p * vec2(0.85, 1.0));
	float v = smoothstep(radius, 1.45, d);
	COLOR = vec4(mix(vec3(1.0), shade, v * strength * 3.0), 1.0);
}
