shader_type canvas_item;
render_mode blend_add, unshaded;

varying vec2 offset_from_coals;
varying float opacity;
instance uniform float fire_gain = 1.0;

void vertex() {
	offset_from_coals = VERTEX - vec2(860.0, 835.0);
	opacity = COLOR.a;
}

void fragment() {
	vec3 art = texture(TEXTURE, UV).rgb;
	float warmth = smoothstep(0.10, 0.43, art.r - art.b);
	float distance_to_coals = length(offset_from_coals / vec2(102.0, 49.0));
	float mask = (1.0 - smoothstep(0.45, 1.0, distance_to_coals)) * warmth;

	COLOR = vec4(1.0, 0.48, 0.11, opacity * mask * 0.15 * fire_gain);
}
