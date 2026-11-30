shader_type canvas_item;
render_mode unshaded, blend_add;

uniform mat4 body_to_effect;
uniform float sprite_up_uv = -1.0;
uniform float head_y;
uniform float front_y;
uniform float strength;
varying vec2 effect_position;

void vertex() {
	effect_position = (body_to_effect * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec4 body = texture(TEXTURE, UV);
	vec2 up = vec2(0.0, sprite_up_uv * 5.0) * TEXTURE_PIXEL_SIZE;
	float upper_edge = 1.0 - texture(TEXTURE, UV + up).a;
	float y = effect_position.y;
	float horizontal = effect_position.x / 12.5;
	float falloff = exp(-horizontal * horizontal);
	float contact = 1.0 - smoothstep(front_y - 10.0, front_y, y);
	float shoulder_distance = (y - head_y - 8.0) / 7.0;
	float front_distance = (y - front_y + 9.0) / 9.0;
	float shoulder = exp(-shoulder_distance * shoulder_distance);
	float wash = exp(-front_distance * front_distance);
	float surface = mix(0.35, 1.0, max(body.r, max(body.g, body.b)));
	float alpha = body.a * contact * falloff * strength
		* (upper_edge * (0.18 + 0.46 * shoulder) + surface * (0.12 * shoulder + 0.17 * wash));
	COLOR = vec4(1.0, 0.82, 0.52, alpha);
}
