shader_type canvas_item;
render_mode unshaded;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform float span;
uniform float clock;
uniform float radius;
uniform float growth;
uniform float activity;
uniform float irregularity = 0.13;
uniform float surface_scale = 1.0;
uniform vec4 shadow : source_color = vec4(0.055, 0.046, 0.035, 1.0);
uniform vec4 tissue : source_color = vec4(0.22, 0.29, 0.115, 1.0);
uniform vec4 light : source_color = vec4(0.63, 0.69, 0.28, 1.0);

void fragment() {
	vec2 p = (UV - 0.5) * span;
	vec2 q = p * vec2(0.89, 1.24);
	float distance_to_center = length(q);
	if (distance_to_center > radius * (1.0 + irregularity * 1.2) + 0.15) {
		discard;
	}
	// The perimeter samples a fixed contour. Only the fine skin moves.
	vec2 direction = q / max(distance_to_center, 0.001);
	float outline = texture(grain, direction * 0.28 + 0.51).r - 0.5;
	float ripple = sin(6.0 * direction.x + 8.0 * direction.y + clock * 0.9);
	vec2 uv = p * surface_scale + vec2(0.005, -0.003) * clock;
	float broad = texture(grain, uv * 0.65 + 0.21).r;
	float fine = texture(grain, uv * 2.7 + 0.47).r;
	float edge = radius * (1.0 + irregularity * (outline * 1.9 + (broad - 0.5) * 0.64)
		+ 0.045 * sin(direction.x * 4.0 - direction.y * 3.0)
		+ 0.009 * ripple) - distance_to_center;
	edge += (fine - 0.5) * 0.026;
	float mask = smoothstep(-0.012, 0.006, edge);
	float rim = exp(-abs(edge) * 44.0);
	float folds = texture(grain, uv * 1.28 + (broad - 0.5) * 0.12).r;
	float membrane = exp(-abs(folds - 0.53) * 25.0);
	float wet = smoothstep(0.53, 0.78, fine + (broad - 0.5) * 0.28);
	float pulse = 0.5 + 0.5 * sin(clock * 1.3 + broad * 9.0);
	vec3 color = mix(shadow.rgb, tissue.rgb, smoothstep(0.26, 0.82, broad * 0.52 + folds * 0.48));
	color += light.rgb * (membrane * 0.16 + wet * 0.19 + rim * (0.18 + 0.19 * pulse));
	color *= 0.82 + growth * 0.18 + activity * 0.18;
	float halo = exp(-max(-edge, 0.0) * 23.0) * 0.13;
	COLOR = vec4(color, mask * 0.94 + halo * (1.0 - mask));
}
