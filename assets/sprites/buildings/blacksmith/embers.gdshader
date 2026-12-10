shader_type canvas_item;
render_mode blend_add, unshaded;

varying vec2 offset_from_coals;
varying float opacity;

void vertex() {
	offset_from_coals = VERTEX - vec2(860.0, 835.0);
	opacity = COLOR.a;
}

void fragment() {
	vec3 art = texture(TEXTURE, UV).rgb;
	float warmth = smoothstep(0.10, 0.43, art.r - art.b);
	float distance_to_coals = length(offset_from_coals / vec2(102.0, 49.0));
	float mask = (1.0 - smoothstep(0.45, 1.0, distance_to_coals)) * warmth;

	// Slow changes in the heat mix with faster, uneven glints across the bed.
	float heat = 0.11 + 0.065 * sin(TIME * 3.6) + 0.042 * sin(TIME * 6.7);
	vec2 cluster = floor(offset_from_coals / 14.0);
	float glint = max(sin(TIME * 8.3 + dot(cluster, vec2(1.37, 2.19))), 0.0);
	COLOR = vec4(1.0, 0.48, 0.11, opacity * mask * (heat + 0.13 * glint));
}
