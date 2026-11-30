shader_type canvas_item;
render_mode unshaded;

uniform float top_y;
uniform float head_y;
uniform float feet_y;
uniform float front_y;
uniform float elapsed;
uniform float strength;
uniform bool near_side = false;
varying vec2 effect_position;

void vertex() {
	effect_position = VERTEX;
}

void fragment() {
	float y = effect_position.y;
	float x = effect_position.x;
	float body = smoothstep(head_y - 4.0, head_y + 13.0, y);
	// Narrow above, wider around the shoulders, with a soft edge at the moving front.
	float width = mix(0.88, 1.16, body);
	float slide = y - elapsed * 35.0;
	float drift = sin(slide * 0.047) * 0.8;
	float column = (x - drift) / width;
	float band = (floor(column * 1.65) + 0.5) / 1.65;
	float air = exp(-column * column / 133.0);
	float core = exp(-(band + 1.5) * (band + 1.5) / 10.0);
	float left_ray = exp(-(band + 7.6) * (band + 7.6) / 5.0);
	float right_ray = exp(-(band - 5.1) * (band - 5.1) / 6.0);
	float streak = 0.76 + 0.13 * sin(slide * 0.10 + band * 1.41) + 0.11 * sin(slide * 0.21 - band);
	float shape = air * 0.08 + (core * 0.60 + left_ray * 0.19 + right_ray * 0.30) * streak;
	shape *= 1.0 - smoothstep(15.0, 22.5, abs(x));
	float coverage = smoothstep(top_y, top_y + 28.0, y) * (1.0 - smoothstep(front_y - 11.0, front_y, y));
	if (near_side) {
		// Side strands pass in front below the health bar and leave the centre of the costume clear.
		shape *= smoothstep(head_y, head_y + 7.0, y) * (0.08 + 0.40 * smoothstep(2.0, 10.0, abs(x)));
	}
	float grounded = 1.0 - smoothstep(feet_y - 3.0, feet_y + 3.0, y);
	float gold = clamp(core * 0.89 + right_ray * 0.28 + left_ray * 0.24, 0.0, 1.0);
	vec3 light = mix(vec3(0.73, 0.49, 0.26), vec3(1.0, 0.92, 0.73), gold);
	COLOR = vec4(light, shape * coverage * grounded * strength);
}
