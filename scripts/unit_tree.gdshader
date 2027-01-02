shader_type canvas_item;
render_mode unshaded;

uniform float growth;
uniform float clock;
uniform float activity;
uniform float wither;
uniform float infection;

void fragment() {
	vec2 p = UV;
	float root = smoothstep(0.69, 0.96, p.y);
	float height = (0.735 - p.y) / 0.735;
	float spread = abs(p.x - 0.49);
	// Twigs at the sides unfurl later than the heartwood at the same height.
	float bud = smoothstep(0.1, 0.46, spread) * (1.0 - root);
	float age = height * 0.86 + 0.06 * bud + 0.012 * sin(p.x * 46.0 + p.y * 19.0);
	float edge = smoothstep(-0.025, 0.012, growth - age);
	float width = mix(0.74, 1.0, sqrt(growth));
	float bend = 0.49 + 0.047 * sin(p.y * 17.0);
	p.x = bend + (p.x - bend) / mix(width, 1.0, max(bud, smoothstep(0.63, 0.79, p.y)));
	p.x = bend + (p.x - bend) / mix(0.55, 1.0, smoothstep(-0.02, 0.12, growth - age));
	float pulse = sin(clock * 8.0 + UV.y * 24.0 - spread * root * 19.0);
	p.x += (0.002 + 0.009 * activity) * (root + bud) * sin(clock * 1.4 + UV.y * 12.0);
	p.y += root * (0.001 + 0.005 * activity) * pulse;
	vec4 bark = texture(TEXTURE, p);
	float vein = max(0.0, bark.g - bark.b) * 3.0;
	float sap = pow(max(0.0, pulse), 4.0) * activity;
	bark.rgb *= 1.1 + 0.17 * growth;
	bark.rgb += vec3(0.32, 0.44, 0.09) * (sap * (0.3 + vein) + vein * (infection + growth * 0.45));
	bark.rgb = mix(bark.rgb, vec3(bark.r * 0.65, bark.g * 0.46, bark.b * 0.35), wither * (1.0 - root));
	bark.a *= max(smoothstep(0.715, 0.77, p.y), edge) * step(0.0, p.x) * step(p.x, 1.0);
	COLOR = bark;
}
