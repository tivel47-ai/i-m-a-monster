uniform float weather_rain = 0.0;
uniform float weather_wetness = 0.0;
uniform float weather_time = 0.0;

float weather_hash(vec2 seed) {
	vec3 value = fract(vec3(seed.xyx) * 0.1031);
	value += dot(value, value.yzx + 33.33);
	return fract((value.x + value.y) * value.z);
}

vec3 wet_finish(vec3 color, float darkening, float sheen) {
	float highlights = smoothstep(0.26, 0.62, dot(color, vec3(0.30, 0.58, 0.12)));
	return color * (1.0 - weather_wetness * darkening)
		+ vec3(0.68, 0.81, 0.87) * highlights * weather_wetness * sheen;
}

// Each cell has a staggered impact. The center and maximum radius stay inside the cell.
vec4 impact_cell(vec2 world, float cell_size, float frequency, float margin) {
	const float ground_depth = 0.9510565; // sin(72 degrees)
	vec2 grid = vec2(world.x, world.y / ground_depth) / cell_size;
	vec2 cell = floor(grid);
	float offset = weather_hash(cell + 19.7);
	float time = weather_time * frequency * (0.78 + offset * 0.45) + offset;
	float cycle = floor(time);
	vec2 key = cell + vec2(cycle * 7.31, cycle * 11.57);
	vec2 center = mix(vec2(margin), vec2(1.0 - margin), vec2(weather_hash(key), weather_hash(key + 21.7)));
	float gate = smoothstep(offset - 0.10, offset + 0.12, weather_rain);
	return vec4(fract(grid) - center, fract(time), gate);
}

float water_ring(vec2 world, float cell_size, float frequency) {
	vec4 hit = impact_cell(world, cell_size, frequency, 0.28);
	float life = smoothstep(0.0, 0.12, hit.z) * (1.0 - smoothstep(0.50, 1.0, hit.z));
	float radius = mix(0.029, 0.23, hit.z);
	// hit.xy is already in ground-plane coordinates. Keep the rim fine at small zooms.
	float edge = abs(length(hit.xy) - radius);
	return (1.0 - smoothstep(0.009, 0.035, edge)) * hit.w * life;
}

float surface_splash(vec2 world, float grid) {
	vec4 hit = impact_cell(world, grid, 1.86, 0.12);
	// Brief broken beads on solid surfaces, on a smaller scale than water rings.
	float spread = 0.019 + hit.z * 0.24;
	float lift = -0.035 * sin(clamp(hit.z * 3.2, 0.0, 1.0) * 3.14159);
	float beads = length(vec2(abs(hit.x) - spread, hit.y - lift));
	float spray = (1.0 - smoothstep(0.012, 0.041, beads)) * (1.0 - smoothstep(0.10, 0.30, hit.z));
	float drop = (1.0 - smoothstep(0.016, 0.042, length(hit.xy))) * (1.0 - smoothstep(0.025, 0.12, hit.z));
	return (spray + 0.66 * drop) * hit.w;
}
