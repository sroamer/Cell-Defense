shader_type spatial;
render_mode cull_disabled;

uniform float pulse_time = 0.0;
uniform vec3 vessel_tint : source_color = vec3(1.0);

void vertex() {
	float wave = sin(pulse_time * 2.3 - UV.x * 2.4);
	VERTEX += NORMAL * (0.018 * wave);
}

vec2 hash2(vec2 p) {
	return fract(sin(vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}

void fragment() {
	vec2 p = UV * vec2(2.0, 7.0);
	vec2 cell = floor(p);
	vec2 local = fract(p);
	float nearest = 1.0;
	float second = 1.0;
	for (int x = -1; x <= 1; x++) {
		for (int y = -1; y <= 1; y++) {
			vec2 neighbor = vec2(float(x), float(y));
			vec2 center = 0.2 + 0.6 * hash2(cell + neighbor);
			float distance = length(neighbor + center - local);
			second = max(nearest, min(second, distance));
			nearest = min(nearest, distance);
		}
	}
	float cell_edge = 1.0 - smoothstep(0.025, 0.1, second - nearest);
	float cell_center = 1.0 - smoothstep(0.16, 0.42, nearest);
	float edge = pow(1.0 - max(dot(normalize(NORMAL), normalize(VIEW)), 0.0), 2.0);
	ALBEDO = mix(vec3(0.52, 0.015, 0.04), vec3(0.95, 0.09, 0.13), 0.34 + 0.16 * cell_edge + 0.14 * cell_center);
	ALBEDO += vec3(0.14, 0.025, 0.03) * edge;
	float round_light = 0.3 + 0.95 * smoothstep(-0.8, 0.9, sin(UV.y * 6.2831853));
	ALBEDO *= vessel_tint * round_light;
	ROUGHNESS = 0.27;
	SPECULAR = 0.65;
	EMISSION = vec3(0.035, 0.003, 0.005) * vessel_tint * (0.6 + edge);
}
