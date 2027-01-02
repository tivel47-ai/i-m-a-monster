shader_type canvas_item;
render_mode unshaded;

uniform float clock;
uniform float activity;
uniform bool shadowed = false;
uniform float pulse_amplitude = 0.024;
uniform float pulse_frequency = 1.55;
uniform vec4 glow : source_color = vec4(0.66, 0.73, 0.29, 1.0);

void fragment() {
	vec2 p = UV - 0.5;
	float breath = sin(clock * pulse_frequency);
	float swell = 1.0 + pulse_amplitude * breath + activity * 0.055;
	vec2 uv = p / swell + 0.5;
	uv += 0.005 * sin(p.yx * 19.0 + clock * 1.2) * (1.0 + activity);
	vec4 icon = texture(TEXTURE, uv);
	if (shadowed) {
		icon.rgb = min(icon.rgb, vec3(0.11)) * 0.55;
	}
	float shine = smoothstep(0.14, 0.48, icon.r);
	float flow = 0.5 + 0.5 * sin(clock * 1.6 + p.y * 13.0 + p.x * 5.0);
	icon.rgb *= 0.88 + 0.1 * breath + 0.16 * activity;
	icon.rgb += glow.rgb * (0.08 + 0.13 * flow + 0.32 * activity) * (1.0 - shine);
	COLOR = icon;
}
