shader_type canvas_item;
render_mode unshaded, blend_add;

varying float strength;

void vertex() {
	strength = COLOR.a;
}

float fiber(vec2 uv, vec2 point, vec2 tangent, float intensity) {
	vec2 offset = uv - point;
	vec2 local = vec2(dot(offset, tangent), dot(offset, vec2(-tangent.y, tangent.x)));
	float filament = 1.0 - smoothstep(0.0, 1.0, length(local / vec2(0.030, 0.014)));
	float spill = 1.0 - smoothstep(0.0, 1.0, length(local / vec2(0.090, 0.065)));
	return (0.71 * filament + 0.29 * spill) * intensity;
}

void fragment() {
	// Follow short, disconnected points on the common painted bark cutout.
	float glow = fiber(UV, vec2(0.30, 0.25), vec2(0.8, -0.6), 1.0);
	glow += fiber(UV, vec2(0.81, 0.49), vec2(0.6, 0.8), 0.80);
	glow += fiber(UV, vec2(0.32, 0.77), vec2(0.8, 0.6), 0.88);
	glow += fiber(UV, vec2(0.41, 0.13), vec2(1.0, 0.0), 0.43);
	glow += fiber(UV, vec2(0.69, 0.72), vec2(0.8, -0.6), 0.28);
	float bark = smoothstep(0.08, 0.72, texture(TEXTURE, UV).a);
	COLOR = vec4(vec3(0.73, 0.70, 0.37), glow * mix(0.30, 1.0, bark) * strength);
}
