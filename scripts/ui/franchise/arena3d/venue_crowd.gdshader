shader_type spatial;
// Crowd members (MultiMesh, instance colour = shirt or skin). Some people bounce and sway now and then: the phase
// comes from the instance's world position, so it costs nothing on the CPU and nothing per frame beyond the vertex shader.

uniform float bob = 1.0;      // 0 = still crowd
uniform float tint = 1.0;     // slight darkening in bad weather
uniform float hype = 0.0;     // 0 = the usual crowd, 1 = on its feet (the pregame line-ups)
uniform float thin = 0.0;     // share of the crowd left out (a sparse away end)
uniform float glow = 0.0;     // self-lit shirts and phone flashes, so a crowd reads with the arena lights down

varying float v_h;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float h = fract(sin(dot(wp.xz, vec2(12.9898, 78.233)) + wp.y * 3.1) * 43758.5453);
	v_h = h;
	float ph = h * 40.0 + TIME * (3.0 + h * 3.0);
	float cheer = step(0.5 - 0.45 * hype, fract(h * 7.3 + floor(TIME * 0.3 + h * 5.0) * 0.37));
	float up = max(0.0, sin(ph)) * (0.2 + 0.12 * hype) * cheer * bob;
	float w = smoothstep(0.15, 0.95, VERTEX.y);
	VERTEX.y += up * w;
	VERTEX.x += sin(ph * 0.5) * 0.04 * cheer * bob * w;
	VERTEX *= step(thin, fract(h * 13.71));   // an empty seat: the person collapses to nothing
}

void fragment() {
	ALBEDO = COLOR.rgb * tint;
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
	float flash = step(0.985, fract(v_h * 37.1 + TIME * (0.35 + v_h * 0.3)));
	EMISSION = (COLOR.rgb * 0.5 + vec3(2.2) * flash) * glow;
}
