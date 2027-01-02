shader_type canvas_item;
render_mode unshaded;

// Browsers use the Compatibility renderer, which draws this stage darker and more
// saturated than Forward+. These weights were fitted between captures of the two.
uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	vec3 matched = vec3(
		dot(c, vec3(0.481, 0.115, 0.112)) + 0.355,
		dot(c, vec3(0.117, 1.021, -0.226)) + 0.054,
		dot(c, vec3(0.087, 0.089, 0.637)) + 0.115);
	// The weights come from the red tissue; leave blue and neutral units alone.
	float redness = (c.r - max(c.g, c.b)) / max(c.r, 0.001);
	float shadow = 1.0 - smoothstep(0.04, 0.12, max(c.r, max(c.g, c.b)));
	COLOR = vec4(mix(c, matched, max(smoothstep(0.05, 0.45, redness), shadow)), 1.0);
}
