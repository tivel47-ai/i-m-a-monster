shader_type canvas_item;

uniform vec2 left_eye;
uniform vec2 right_eye;
uniform float intensity;

float glow(vec2 pixel, vec2 eye) {
	vec2 offset = (pixel - eye) / vec2(2.5, 1.8);
	float distance_sq = dot(offset, offset);
	return 1.0 - smoothstep(0.0, 2.4, distance_sq);
}

void fragment() {
	vec2 pixel = mod(UV / TEXTURE_PIXEL_SIZE, vec2(160.0, 128.0));
	float mask = max(glow(pixel, left_eye), glow(pixel, right_eye));
	COLOR.rgb = mix(COLOR.rgb, vec3(1.0, 0.065, 0.025), intensity * mask);
}
