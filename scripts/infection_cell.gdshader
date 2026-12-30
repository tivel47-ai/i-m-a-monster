shader_type canvas_item;
render_mode unshaded;

uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform float clock;
uniform float maturity;
uniform float flare;
uniform float fade;
uniform float shape;
uniform vec4 tint : source_color;
uniform vec4 inner_light : source_color = vec4(0.74, 0.78, 0.37, 1.0);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	vec2 q = p * vec2(1.0 + 0.2 * shape, 1.0 - 0.08 * shape);
	float phase = clock * (1.5 + maturity * 0.7) + shape * 3.0;
	float beat = sin(phase);
	float noise = texture(grain, q * 0.31 + shape * 0.18).r;
	float film = texture(grain, q * 0.65 + vec2(0.0, clock * 0.009)).r;
	float body = 0.61 + 0.09 * (noise - 0.5) + 0.03 * beat - length(q);
	float buds = -1.0;
	// Each new stage adds local lobes around one nucleus.
	for (int i = 0; i < 8; i++) {
		float index = float(i);
		float angle = index * 2.4 + shape * 1.8;
		vec2 center = vec2(cos(angle), sin(angle)) * (0.59 + 0.045 * sin(index * 9.0));
		float develop = clamp(maturity * 8.0 - index, 0.0, 1.0);
		float size = (0.25 + 0.038 * cos(index * 5.0 + phase)) * develop;
		buds = max(buds, size - length(q - center));
	}
	float edge = max(body, buds) + 0.085 * (film - 0.5);
	float skin = smoothstep(-0.026, 0.018, edge);
	float rim = exp(-abs(edge) * 17.0);
	float cavity = length(q + vec2(0.055, 0.04) + (noise - 0.5) * 0.19);
	float seed = exp(-cavity * cavity * 22.0);
	float lining = exp(-abs(cavity - 0.33) * 30.0);
	float pits = smoothstep(0.55, 0.82, film);
	float glint = smoothstep(0.65, 0.83, noise) * (1.0 - smoothstep(0.0, 0.5, q.y));
	vec3 color = tint.rgb * (0.12 + 0.62 * noise + 0.22 * rim);
	color *= 1.0 - 0.64 * pits;
	color += inner_light.rgb * (seed * (0.32 + 0.09 * beat) + lining * 0.16
		+ rim * 0.17 + glint * 0.24 + flare * 0.21);
	color *= 0.82 + 0.18 * maturity;
	COLOR = vec4(color, fade * (skin + (1.0 - skin) * exp(-abs(edge) * 7.0) * 0.25));
}
