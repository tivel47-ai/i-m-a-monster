shader_type canvas_item;
render_mode unshaded;

uniform sampler2D dirt : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint = vec3(1.0);
uniform float strength = 0.6;
varying vec2 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

float grain(vec2 cell) {
	vec3 value = fract(vec3(cell.xyx) * 0.1031);
	value += dot(value, value.yzx + 33.33);
	return fract((value.x + value.y) * value.z);
}

float noise_at(vec2 point) {
	vec2 cell = floor(point);
	vec2 weight = smoothstep(vec2(0.0), vec2(1.0), fract(point));
	return mix(mix(grain(cell), grain(cell + vec2(1.0, 0.0)), weight.x),
		mix(grain(cell + vec2(0.0, 1.0)), grain(cell + 1.0), weight.x), weight.y);
}

void fragment() {
	vec2 tile = world_position / 185.0;
	vec2 border = min(fract(tile), 1.0 - fract(tile));
	vec3 color = mix(texture(dirt, tile + vec2(0.46, 0.57)).rgb, texture(dirt, tile).rgb,
		smoothstep(0.0, 0.14, min(border.x, border.y)));
	float mottling = noise_at(world_position / 11.0) * 0.65 + noise_at(world_position / 3.8) * 0.35;
	vec2 local = (UV - vec2(0.5)) * 2.0;
	float radius = length(local) + (mottling - 0.5) * 0.36;
	float mask = (1.0 - smoothstep(0.19, 0.96, radius)) * mix(0.6, 1.0, mottling);
	// Each sprite has a fully transparent margin even with the irregular outline.
	mask *= 1.0 - smoothstep(0.84, 0.99, max(abs(local.x), abs(local.y)));
	COLOR = vec4(color * tint, mask * strength);
}
