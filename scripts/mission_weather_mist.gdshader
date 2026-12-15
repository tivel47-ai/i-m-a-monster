shader_type canvas_item;
render_mode unshaded;

uniform sampler2D noise_map : filter_linear, repeat_enable;
uniform vec2 mist_offset;
uniform float density;
varying vec2 world_point;
varying float patch_weight;

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	patch_weight = COLOR.a;
}

void fragment() {
	vec2 texcoord = (world_point - mist_offset) / vec2(642.0, 264.0);
	float trim = 1.0 - smoothstep(0.17, 1.0, length(UV * 2.0 - 1.0));
	float pattern = texture(noise_map, texcoord).r;
	pattern = smoothstep(0.32, 0.79, pattern);
	COLOR = vec4(vec3(0.58, 0.65, 0.64), trim * pattern * density * patch_weight);
}
