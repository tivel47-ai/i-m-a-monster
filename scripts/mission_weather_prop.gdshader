shader_type canvas_item;
render_mode unshaded;
#include "mission_weather_surface.gdshaderinc"

// 0 stone, 1 roof and outer wall, 2 puddle.
uniform int surface_kind;
instance uniform float roof_cutoff;
varying vec2 world_point;

void vertex() {
	world_point = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	if (surface_kind == 2) {
		vec4 paint = texture(TEXTURE, UV);
		float waterline = smoothstep(0.001, 0.029, paint.b - paint.r)
			* smoothstep(0.52, 0.94, paint.a);
		COLOR.rgb = mix(COLOR.rgb, wet_finish(COLOR.rgb, 0.11, 0.18), waterline);
		if (weather_rain > 0.005) {
			COLOR.rgb += vec3(0.25, 0.32, 0.36) * waterline * water_ring(world_point, 10.5, 1.36);
		}
	} else {
		float roof = surface_kind == 1 ? 1.0 - smoothstep(roof_cutoff - 7.0, roof_cutoff, world_point.y) : 0.0;
		COLOR.rgb = wet_finish(COLOR.rgb, mix(0.21, 0.31, roof), mix(0.046, 0.065, roof));
		if (weather_rain > 0.005) {
			COLOR.rgb += vec3(0.25, 0.30, 0.35) * surface_splash(world_point, 22.0)
				* mix(0.30, 1.0, weather_rain) * mix(0.3, 1.0, roof);
		}
	}
}
