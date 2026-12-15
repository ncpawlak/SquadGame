class_name CombineSky
extends RefCounted
## Clear-day open-air look for the Combine Center: a blue gradient sky with static fbm clouds, a warm sun with
## soft shadows, sky ambient light and a filmic tonemap tuned so the light concrete doesn't wash out.
## The palette is arena3d's clear-weather sky; the clouds are a small sky shader (GL Compatibility safe).

const SUN_ROTATION := Vector3(-52, 35, 0)
const TOP := Color(0.2, 0.4, 0.76)
const HORIZON := Color(0.62, 0.75, 0.92)
const GROUND := Color(0.32, 0.35, 0.38)

const SHADER := """
shader_type sky;

uniform vec3 top_color : source_color;
uniform vec3 horizon_color : source_color;
uniform vec3 ground_color : source_color;
uniform float cloud_cover = 0.52;
uniform float cloud_scale = 1.6;
uniform vec2 cloud_drift = vec2(0.004, 0.0015);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int k = 0; k < 5; k++) {
		v += a * noise(p);
		p = p * 2.03 + vec2(17.0, 9.0);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float h = d.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(horizon_color, top_color, pow(h, 0.55));
		// Clouds on a flat layer overhead, thinning toward the horizon.
		vec2 uv = d.xz / (h + 0.12) * cloud_scale;
		float n = fbm(uv);
		float c = smoothstep(cloud_cover, cloud_cover + 0.22, n) * smoothstep(0.0, 0.18, h);
		float shade = 0.82 + 0.18 * smoothstep(cloud_cover, cloud_cover + 0.35, fbm(uv + vec2(0.06, 0.04)));
		col = mix(col, vec3(1.0, 0.99, 0.97) * shade, c * 0.9);
	} else {
		col = mix(horizon_color, ground_color, pow(min(-h * 4.0, 1.0), 0.7));
	}
	if (LIGHT0_ENABLED && !AT_CUBEMAP_PASS) {
		float s = max(dot(d, LIGHT0_DIRECTION), 0.0);
		col += LIGHT0_COLOR * (pow(s, 900.0) * 6.0 + pow(s, 12.0) * 0.18);
	}
	COLOR = col;
}
"""


## The sky material (one shared shader, fresh uniforms per call).
static func material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("top_color", TOP)
	m.set_shader_parameter("horizon_color", HORIZON)
	m.set_shader_parameter("ground_color", GROUND)
	return m


static func environment() -> Environment:
	var sky := Sky.new()
	sky.sky_material = material()
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.75
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 0.95
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = HORIZON
	env.fog_density = 0.0012
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.06
	return env


## Warm key light aimed the way the sky's sun disc sits, with soft parallel-split shadows.
static func sun() -> DirectionalLight3D:
	var s := DirectionalLight3D.new()
	s.name = "Sun"
	s.rotation_degrees = SUN_ROTATION
	s.light_energy = 1.1
	s.light_color = Color(1.0, 0.93, 0.8)
	s.shadow_enabled = true
	s.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	s.directional_shadow_max_distance = 160.0
	s.directional_shadow_split_1 = 0.25
	s.shadow_bias = 0.04
	s.shadow_normal_bias = 1.2
	s.shadow_blur = 1.6
	return s
