shader_type spatial;
// Ground ring under a soldier: a base ring in the team kit colour and, around it, a circular HP arc.
// Full circle at 100%; it drains clockwise from the screen-top, leaving a short white trail where HP was just
// lost; the arc shifts kit colour -> amber -> red as HP drops. One unshaded quad, no glow.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 kit : source_color = vec3(0.3, 0.6, 1.0);
uniform float hp = 1.0;
uniform float trail = 1.0;
uniform float alpha = 1.0;
uniform float emphasis = 0.0;            // 0..1: the followed soldier's ring is thicker and brighter
uniform vec2 view_up = vec2(0.0, 1.0);   // world (x, z) direction that points up the screen

float band(float r, float a, float b, float aa) {
	return smoothstep(a - aa, a + aa, r) * (1.0 - smoothstep(b - aa, b + aa, r));
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float aa = max(fwidth(r) * 1.1, 0.004);
	vec2 up = normalize(view_up);
	vec2 right = vec2(-up.y, up.x);
	float t = fract(atan(dot(p, right), dot(p, up)) / TAU);   // 0 at the top, grows clockwise

	float e = emphasis;
	// layout (radius, 1 = plane edge): outline | solid kit band | dark gap | HP arc | outline
	float base_a = 0.28 - 0.03 * e;
	float base_b = 0.60 + 0.03 * e;
	float arc_a = 0.67 - 0.03 * e;
	float arc_b = 0.93;
	float dark = 0.82;

	// thin dark outlines and a faint dark disc so the colours read on white snow / sand and on asphalt alike
	float outline = band(r, base_a - 0.05, base_b + 0.02, aa) + band(r, arc_a - 0.02, arc_b + 0.05, aa);
	float a = clamp(outline, 0.0, 1.0) * dark;
	vec3 col = vec3(0.02, 0.025, 0.04);

	// base ring: solid team colour
	vec3 base_col = mix(kit, vec3(1.0), 0.25 * e) * 0.92;
	float b = band(r, base_a, base_b, aa);
	col = mix(col, base_col, b);
	a = max(a, b);

	// HP arc: brighter than the base (lifted toward white) so it never merges with it
	float arc = band(r, arc_a, arc_b, aa);
	float rem_start = 1.0 - hp;
	float trail_start = 1.0 - max(trail, hp);
	vec3 hp_col = kit;
	if (hp < 0.6) hp_col = mix(vec3(1.0, 0.72, 0.1), kit, smoothstep(0.3, 0.6, hp));
	if (hp < 0.3) hp_col = mix(vec3(0.95, 0.15, 0.12), vec3(1.0, 0.72, 0.1), smoothstep(0.0, 0.3, hp));
	hp_col = mix(hp_col, vec3(1.0), 0.38 + 0.15 * e);
	vec3 arc_col = vec3(0.03, 0.035, 0.05);   // drained track
	float arc_a_out = 0.6;
	if (t >= rem_start) {
		arc_col = hp_col;
		arc_a_out = 1.0;
	} else if (t >= trail_start) {
		arc_col = vec3(1.0);
		arc_a_out = 0.95;
	}
	col = mix(col, arc_col, arc);
	a = max(a, arc * arc_a_out);

	ALBEDO = col;
	ALPHA = a * alpha;
}
