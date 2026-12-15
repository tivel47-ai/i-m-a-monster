shader_type canvas_item;
render_mode unshaded;

uniform sampler2D noise_map : filter_linear, repeat_enable;
uniform sampler2D shelter_map : filter_linear, repeat_disable;
uniform vec2 map_start;
uniform vec2 map_size;
uniform vec2 mist_offset;
uniform vec2 rain_offset;
uniform vec2 dense_rain_offset;
uniform float rain_lean;
uniform float rain;
uniform float fog;

varying vec2 world_point;

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

float cell_hash(vec2 seed) {
	vec3 p = fract(vec3(seed.xyx) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float streaks(vec2 world, vec2 offset, vec2 spacing, float amount, float seed) {
	vec2 grid = (world - offset) / spacing;
	// Tilt about the center of the moving row. The streak fades out before the row boundary.
	grid.x -= (fract(grid.y) - 0.5) * spacing.y * rain_lean / spacing.x;
	vec2 cell = floor(grid);
	vec2 local = fract(grid);
	float choice = cell_hash(cell + seed);
	float coverage = smoothstep(choice - 0.08, choice + 0.10, amount);
	float center = mix(0.11, 0.89, cell_hash(cell - seed));
	float across = abs(local.x - center) * spacing.x;
	float width = max(0.55, fwidth(world.x) * 0.44);
	float beam = 1.0 - smoothstep(width * 0.18, width, across);
	float start = mix(0.05, 0.51, cell_hash(cell + 42.6));
	float trail = max(local.y - start, 0.0);
	float length = mix(0.15, 0.42, choice);
	float body = smoothstep(start, start + 0.04, local.y) * (1.0 - smoothstep(length * 0.47, length, trail));
	return beam * body * coverage;
}

void fragment() {
	vec2 uv = (world_point - mist_offset) / vec2(1170.0, 550.0);
	float far_gain = mix(0.82, 0.58, smoothstep(0.31, 0.86, rain));
	float distance_fade = mix(1.0, far_gain, smoothstep(0.95, 2.25, fwidth(world_point.x)));
	float vapor = 0.0;
	if (fog > 0.003 || rain > 0.65) {
		float pattern = texture(noise_map, uv).r * 0.72 + texture(noise_map, uv * 1.7 + 0.37).r * 0.28;
		vapor = smoothstep(0.18, 0.83, pattern) * (fog * 0.47 + smoothstep(0.64, 1.0, rain) * 0.14);
	}
	float drops = 0.0;
	if (rain > 0.005) {
		float shelter = texture(shelter_map, (world_point - map_start) / map_size).r;
		if (shelter < 0.98) {
			drops = streaks(world_point, rain_offset, vec2(20.0, 53.0), rain * 0.94, 8.3);
			if (rain > 0.39) {
				drops += 0.72 * streaks(world_point, dense_rain_offset, vec2(29.0, 68.0),
					smoothstep(0.39, 1.0, rain) * 0.81 * distance_fade, 137.5);
			}
			drops *= (1.0 - shelter) * mix(0.50, 0.85, rain) * distance_fade;
		}
	}
	vec3 color = mix(vec3(0.63, 0.69, 0.70), vec3(0.73, 0.82, 0.86), clamp(drops, 0.0, 1.0));
	COLOR = vec4(color, min(0.70, vapor + drops));
}
