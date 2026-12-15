shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float half_width = 0.91 * pow(max(1.0 - abs(p.x), 0.0), 0.7);
	float curve = 0.28 * p.x * p.x - 0.10;
	float across = abs(p.y - curve);
	float edge = max(across - half_width, abs(p.x) - 0.96);
	float silhouette = 1.0 - smoothstep(-0.15, 0.07, edge);
	float vein = (1.0 - smoothstep(0.02, 0.17, across)) * 0.31;
	COLOR = vec4(COLOR.rgb * (0.71 + 0.24 * step(curve, p.y) + vein), COLOR.a * silhouette);
}
