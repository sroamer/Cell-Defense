shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D tissue_noise : repeat_enable, filter_linear_mipmap;

void fragment() {
	float cloud = texture(tissue_noise, UV * 2.0).r;
	float fine = texture(tissue_noise, UV * 6.0 + vec2(0.21, 0.37)).r;
	float folds = smoothstep(0.48, 0.72, texture(tissue_noise, UV * vec2(3.0, 7.0)).r);
	ALBEDO = mix(vec3(0.018, 0.001, 0.004), vec3(0.16, 0.008, 0.018), cloud * 0.8 + fine * 0.2);
	ALBEDO += vec3(0.018, 0.004, 0.01) * folds;
}
