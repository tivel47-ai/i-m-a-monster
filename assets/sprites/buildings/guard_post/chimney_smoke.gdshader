shader_type canvas_item;
render_mode unshaded;

instance uniform float phase_seconds = 0.0;
uniform float density_boost : hint_range(0.0, 1.0) = 0.0;
uniform float weather_time = -1.0;
uniform vec2 wind_velocity;

varying vec2 offset_from_flue;
varying float opacity;

void vertex() {
	offset_from_flue = VERTEX;
	if (weather_time >= 0.0) {
		vec2 wind_axis = normalize(MODEL_MATRIX[0].xy);
		vec2 world_up = normalize(MODEL_MATRIX[1].xy);
		vec2 drift = vec2(dot(wind_velocity, wind_axis), dot(wind_velocity, world_up));
		float rise = max(0.0, -VERTEX.y);
		VERTEX.x += rise * drift.x * 1.02;
		VERTEX.y += rise * drift.y * 0.54;
	}
	opacity = COLOR.a;
}

void fragment() {
	float time = (weather_time >= 0.0 ? weather_time : TIME) + phase_seconds;
	vec2 point = floor(offset_from_flue / 3.5) * 3.5;
	float smoke = 0.0;
	float rise_in = mix(0.11, 0.035, density_boost);
	float fade_start = mix(0.23, 0.43, density_boost);
	vec2 puff_scale = mix(vec2(1.0), vec2(1.42, 1.26), density_boost);
	for (int i = 0; i < 7; i++) {
		float seed = float(i);
		float age = fract(time * 0.27 + seed / 7.0);
		float shift = 11.0 * age * sin(time * 1.2 + seed * 2.4);
		if (weather_time < 0.0) {
			shift += 54.0 * age + 67.0 * age * age;
		}
		vec2 center = vec2(shift, -183.0 * age);
		vec2 radius = mix(vec2(10.0, 11.0), vec2(48.0, 35.0), age) * puff_scale;
		vec2 sample_point = (point - center) / radius;
		float clumps = 0.14 * sin(sample_point.x * 8.0 + seed)
			* sin(sample_point.y * 10.0 + time + seed);
		float density = 1.0 - smoothstep(0.42, 1.07, length(sample_point) + clumps);
		float life = smoothstep(0.0, rise_in, age) * (1.0 - smoothstep(fade_start, 1.0, age));
		smoke = max(smoke, density * life);
	}
	float flue_edge = 1.0 - smoothstep(-5.0, 7.0, offset_from_flue.y);
	vec3 ash = mix(vec3(0.57, 0.58, 0.56), vec3(0.76, 0.74, 0.68), smoke);
	COLOR = vec4(ash, smoke * flue_edge * opacity * 0.64);
}
