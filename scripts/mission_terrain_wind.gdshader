shader_type canvas_item;
render_mode unshaded, world_vertex_coords;

uniform float motion_time;
uniform float bend = 18.0;
uniform float flexible_height = 310.0;
uniform vec2 wind_direction = vec2(1.0, 0.0);
uniform float wind_strength = 0.10;

void vertex() {
	// Sprite origins sit at ground level. The roots and lower trunk stay still.
	vec2 origin = MODEL_MATRIX[3].xy;
	vec2 sprite_up = MODEL_MATRIX[1].xy;
	float atlas_height = dot(origin - VERTEX, sprite_up) / dot(sprite_up, sprite_up);
	float influence = smoothstep(3.0, flexible_height, atlas_height);
	float wave = sin(motion_time * 3.1 - dot(origin, wind_direction) * 0.019);
	float flutter = sin(motion_time * 6.3 - origin.x * 0.047 + origin.y * 0.027);
	float lean = wind_strength * (0.58 + 0.32 * wave + 0.10 * flutter);
	VERTEX += influence * bend * length(MODEL_MATRIX[0].xy) * (wind_direction * lean);
}
