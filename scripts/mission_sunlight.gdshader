shader_type canvas_item;
render_mode unshaded, blend_mul;

uniform sampler2D cloud_pattern : filter_linear, repeat_enable;
uniform float cloud_period = 3900.0;
uniform vec2 cloud_offset;
uniform float cloud_cover;
uniform float sunlight_intensity = 1.0;
uniform float sunlight_warmth = 0.72;
uniform float environmental_brightness = 1.0;
uniform float cloud_influence = 1.0;
uniform float lightning = 0.0;

varying vec2 world_point;

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec2 cloud_uv = (world_point - cloud_offset) / cloud_period;
	float pattern = texture(cloud_pattern, cloud_uv).r;
	float cover = clamp(cloud_cover * cloud_influence, 0.0, 1.0);
	float threshold = mix(0.67, 0.47, cover);
	float shade = smoothstep(threshold - 0.065, threshold + 0.090, pattern);
	vec3 sun = mix(vec3(0.98, 0.99, 1.0), vec3(1.0, 0.96, 0.86), sunlight_warmth);
	vec3 sky = vec3(0.71, 0.80, 0.91);
	vec3 diffuse_light = mix(sun, sky, cover * 0.72);
	diffuse_light *= mix(vec3(1.0), vec3(0.72, 0.77, 0.84), shade * cloud_influence);
	vec3 light = mix(vec3(1.0), diffuse_light, sunlight_intensity) * environmental_brightness;
	COLOR = vec4(mix(light, vec3(0.96, 1.02, 1.09), lightning), 1.0);
}
