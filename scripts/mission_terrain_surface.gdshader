shader_type canvas_item;
render_mode unshaded;
#include "mission_weather_surface.gdshaderinc"

uniform sampler2D surface_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec2 tile_size = vec2(200.0);
uniform int surface_kind;
uniform vec2 pattern_axis = vec2(1.0, 0.0);
uniform vec2 pattern_origin;
uniform float furrow_spacing = 14.0;
uniform float motion_time;
uniform sampler2D edge_map : filter_linear, repeat_disable;
uniform vec2 edge_origin;
uniform vec2 edge_size = vec2(1.0);
uniform float edge_texel_size;
uniform sampler2D bank_map : filter_linear, repeat_disable;
uniform vec4 bank_bounds;
uniform sampler2D local_soil_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 local_soil_bounds = vec4(0.0);
uniform vec3 road_tint = vec3(1.0);
uniform sampler2D meadow_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec2 meadow_tile_size;

varying vec2 world_position;
varying vec2 terrain_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	terrain_position = VERTEX;
}

float hash_value(vec2 cell) {
	vec3 p = fract(vec3(cell.xyx) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise_at(vec2 point) {
	vec2 cell = floor(point);
	vec2 part = fract(point);
	part = part * part * (3.0 - 2.0 * part);
	return mix(
		mix(hash_value(cell), hash_value(cell + vec2(1.0, 0.0)), part.x),
		mix(hash_value(cell + vec2(0.0, 1.0)), hash_value(cell + 1.0), part.x),
		part.y
	);
}

vec3 sample_tile(sampler2D tile, vec2 uv, float mip_bias) {
	// Blend across the tile borders while retaining the original detail away from them.
	vec2 edge = min(fract(uv), 1.0 - fract(uv));
	float center_weight = smoothstep(0.0, 0.14, min(edge.x, edge.y));
	return mix(texture(tile, uv + vec2(0.46, 0.57), mip_bias).rgb,
		texture(tile, uv, mip_bias).rgb, center_weight);
}

float surface_mottling(vec2 world) {
	return noise_at(world / 92.0) * 0.7 + noise_at(world / 29.0) * 0.3;
}

vec3 meadow_tint(float mottling) {
	return mix(vec3(0.79, 0.85, 0.91), vec3(1.28, 1.25, 1.18), mottling);
}

vec3 detail_artwork(vec3 paint, vec2 world) {
	// The painting carries the route, ruts and color. Compare mips of the dirt tile
	// to pick up its fine relief without painting the tile's color over the road.
	const vec3 luminance = vec3(0.2126, 0.7152, 0.0722);
	vec2 dirt_uv = world / tile_size;
	vec3 dirt_relief = sample_tile(surface_texture, dirt_uv, 0.0)
		- sample_tile(surface_texture, dirt_uv, 3.0);
	float wetness = smoothstep(-0.022, 0.065, paint.b - paint.r);
	vec3 detailed_soil = paint + dot(dirt_relief, luminance) * mix(1.16, 0.52, wetness);
	// Restore the same world-aligned grass as the meadow where the painted verge
	// is green. Partial coverage keeps the worn transition on narrow footpaths.
	float grass = smoothstep(-0.025, 0.032, paint.g - paint.r);
	vec3 meadow = sample_tile(meadow_texture, world / meadow_tile_size, 0.0)
		* meadow_tint(surface_mottling(world));
	return mix(detailed_soil, meadow, grass * 0.88);
}

float terrain_distance() {
	vec2 uv = (terrain_position - edge_origin) / edge_size;
	float distance = (texture(edge_map, uv).r * 255.0 - 128.0) * (edge_texel_size / 4.0);
	if (surface_kind == 3 || surface_kind == 5) {
		// Irregular, stationary edges. The outer verge breaks up more than the waterline.
		vec2 point = world_position + (surface_kind == 5 ? vec2(116.0, 27.0) : vec2(0.0));
		float roughness = (noise_at(point / 23.0) - 0.5) * 11.0
			+ (noise_at(point / 8.0) - 0.5) * 6.0
			+ (noise_at(point / 3.0) - 0.5) * 2.0;
		distance += roughness * (surface_kind == 5 ? 1.55 : 1.0);
	}
	return distance;
}

vec4 terrain_surface(vec2 world, float opacity) {
	vec2 uv = world / tile_size;
	if (surface_kind == 6) {
		uv = world.yx / tile_size;
	}
	vec3 albedo;
	float distance_to_edge = 0.0;
	if (surface_kind == 1 || surface_kind == 3 || surface_kind == 5) {
		distance_to_edge = terrain_distance();
		if (distance_to_edge <= -5.0) {
			discard;
		}
		if (distance_to_edge < 5.0) {
			// Vary how softly surfaces meet, keeping half coverage on the authored edge.
			float softness = noise_at(world / 145.0 + vec2(3.5, 8.9));
			float spread = mix(2.8, 4.8, softness);
			if (surface_kind == 3) {
				spread = mix(2.1, 3.0, softness);
			}
			opacity *= smoothstep(-spread, spread, distance_to_edge);
		}
	}
	if (surface_kind == 3) {
		// Move the ripples downstream beneath the fixed shoreline.
		uv.x += (noise_at(vec2(world.y / 67.0, motion_time * 0.3)) - 0.5) * 0.07;
		uv.y -= motion_time * 0.072;
		albedo = sample_tile(surface_texture, uv, 0.0);
		float ripples = noise_at(vec2(world.x * 0.036, (world.y - motion_time * 22.0) * 0.16));
		albedo += smoothstep(0.71, 0.97, ripples) * vec3(0.07, 0.11, 0.12);
		// Near the waterline the difference between the two distances gives the local bank width.
		vec2 bank_uv = (terrain_position - bank_bounds.xy) / bank_bounds.zw;
		float bank_distance = (texture(bank_map, bank_uv).r * 255.0 - 128.0) * (edge_texel_size / 4.0);
		float shelf = smoothstep(21.0, 40.0, bank_distance - distance_to_edge);
		float deposits = noise_at(world / 32.0 + vec2(3.0, 11.0));
		shelf *= mix(0.65, 1.0, deposits);
		float gravel = noise_at(world / 5.0);
		float deep = smoothstep(0.0, 6.0 + 17.0 * shelf + 5.0 * gravel, distance_to_edge);
		vec3 shallows = albedo * vec3(1.14, 1.21, 1.16) + vec3(0.042, 0.049, 0.028) * shelf;
		shallows += vec3(0.045, 0.039, 0.028) * shelf * smoothstep(0.76, 0.95, gravel);
		// Submerged stones stay fixed while the water texture moves over them.
		float pebbles = noise_at(world / vec2(3.1, 2.2));
		float bed = smoothstep(0.35, 0.70, deposits) * smoothstep(0.63, 0.77, pebbles);
		shallows += vec3(0.095, 0.084, 0.065) * bed;
		albedo = mix(shallows, albedo, deep);
	} else {
		albedo = sample_tile(surface_texture, uv, 0.0);
		float mottling = surface_mottling(world);
		if (surface_kind == 0) {
			albedo *= meadow_tint(mottling);
		} else if (surface_kind == 1) {
			albedo *= mix(1.06, 1.38, mottling);
			albedo *= road_tint;
			if (local_soil_bounds.z > 0.0) {
				vec2 soil_uv = (terrain_position - local_soil_bounds.xy) / local_soil_bounds.zw;
				if (all(greaterThan(soil_uv, vec2(0.0))) && all(lessThan(soil_uv, vec2(1.0)))) {
					vec4 soil = texture(local_soil_texture, soil_uv);
					albedo = mix(albedo, soil.rgb, soil.a);
				}
			}
		} else if (surface_kind == 2) {
			float cross_row = dot(world - pattern_origin, pattern_axis);
			float clods = noise_at(world / vec2(7.5, 6.0));
			float row = fract((cross_row + (mottling - 0.5) * 2.3 + (clods - 0.5) * 1.8) / furrow_spacing);
			float ridge = smoothstep(0.13, 0.44, row) * (1.0 - smoothstep(0.61, 0.91, row));
			float loose_soil = smoothstep(0.55, 0.88, clods);
			ridge = mix(ridge, 0.52, loose_soil * 0.48);
			vec3 furrow = mix(vec3(0.54, 0.52, 0.49), vec3(1.07, 0.98, 0.89), ridge);
			float wide_bed = smoothstep(14.0, 25.0, furrow_spacing);
			albedo *= mix(furrow, vec3(0.83, 0.77, 0.72), wide_bed * 0.56);
		} else if (surface_kind == 4) {
			float width_along = (world.x - pattern_origin.x) / 12.0;
			float plank = fract(width_along);
			float seam = smoothstep(0.015, 0.09, min(plank, 1.0 - plank));
			float tint = hash_value(vec2(floor(width_along), 0.0));
			albedo *= mix(0.42, 1.08 + tint * 0.30, seam);
			float peg = length(vec2((plank - 0.5) * 12.0, abs(world.y - pattern_origin.y) - 51.0));
			albedo *= mix(0.59, 1.0, smoothstep(0.65, 1.3, peg));
		} else if (surface_kind == 6) {
			albedo *= 1.32;
		} else if (surface_kind == 5) {
			float edge = distance_to_edge;
			float wet = smoothstep(5.0, 24.0, edge + (noise_at(world / 7.0) - 0.5) * 7.0);
			wet *= mix(0.4, 1.0, noise_at(world / 41.0 + vec2(6.1, 5.2)));
			vec3 silt = mix(vec3(1.26, 1.18, 1.04), vec3(1.65, 1.50, 1.31), mottling);
			albedo *= mix(silt, vec3(1.04, 1.09, 1.06), wet);
			float gravel = noise_at(world / 2.2);
			float scatter = noise_at(world / 17.0 + vec2(8.7, 3.4));
			albedo += vec3(0.14, 0.13, 0.11) * smoothstep(0.80, 0.94, gravel) * scatter;
			vec3 grass = sample_tile(meadow_texture, world / meadow_tile_size, 0.0) * meadow_tint(mottling);
			// Irregular tongues of grass and exposed gravel interrupt the outer strip of soil.
			float verge = noise_at(world / vec2(15.0, 26.0) + vec2(9.2, 4.1));
			float turf = 1.0 - smoothstep(0.0, 4.0 + 11.0 * verge, edge);
			turf = max(turf, smoothstep(0.53, 0.8, verge + 0.35 * gravel)
				* (1.0 - smoothstep(5.0, 19.0, edge)));
			albedo = mix(albedo, grass, turf);
		}
	}
	return vec4(albedo, opacity);
}

void fragment() {
	vec4 surface;
	if (surface_kind == 7) {
		if (COLOR.a <= 0.0) {
			discard;
		}
		surface = vec4(detail_artwork(COLOR.rgb, world_position), COLOR.a);
	} else {
		surface = terrain_surface(world_position, COLOR.a);
	}
	if (surface_kind == 3) {
		if (weather_rain > 0.005) {
			float edge = smoothstep(0.0, 4.0, terrain_distance());
			float rings = water_ring(world_position, 23.0, 1.42);
			surface.rgb += vec3(0.17, 0.23, 0.26) * rings * edge * mix(0.56, 1.05, weather_rain);
		}
	} else {
		bool grass = surface_kind == 0;
		bool wood = surface_kind == 4 || surface_kind == 6;
		if (weather_wetness > 0.003) {
			surface.rgb = wet_finish(surface.rgb, grass ? 0.11 : (wood ? 0.25 : 0.23),
				grass ? 0.006 : (wood ? 0.026 : 0.060));
			if (grass) {
				surface.rgb *= mix(vec3(1.0), vec3(0.96, 1.025, 0.99), weather_wetness);
			}
		}
		if (weather_rain > 0.005 && surface_kind != 6) {
			float splash = surface_splash(world_position, 31.0);
			surface.rgb += vec3(0.25, 0.30, 0.34) * splash * mix(0.27, 1.0, weather_rain)
				* (grass ? 0.65 : 1.0);
		}
	}
	COLOR = surface;
}
