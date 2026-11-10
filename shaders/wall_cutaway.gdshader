shader_type canvas_item;

// Maximum number of simultaneous world-space cutaway fade lobes
// (protagonist, heroine, detected enemies, movement/patrol intent waypoints, and cameras).
const int MAX_FADE_LOBES = 24;

// Each lobe is `vec4(center_x, center_y, inner_radius_px, outer_radius_px)` in canvas local pixels.
uniform int fade_lobe_count = 0;
uniform vec4 fade_lobes[MAX_FADE_LOBES];
// For each lobe, the bottom baseline Y (`(source_cell.y + 1) * tile_px * wall_scale_y + grid_offset_y`) of its cell.
// A lobe ONLY fades walls whose `wall_bottom_y >= fade_lobe_source_bottom_y[i] - 2.0`
// (i.e. the trigger is North/behind or beside the wall, NEVER South/in front of the wall).
uniform float fade_lobe_source_bottom_y[MAX_FADE_LOBES];

// Grid canvas origin Y and tile scale (default `2.0` for 1344x1080 sub-viewport).
uniform float grid_offset_y = 84.0;
uniform float tile_px = 32.0;
uniform float wall_scale_y = 2.0;
// Minimum opacity inside the fully-faded core of a cutaway window.
uniform float min_cutaway_alpha = 0.18;
// Strength of the 4x4 Bayer ordered dither across the transition band (`0.0` = pure smooth alpha, `1.0` = full dither).
uniform float dither_strength = 0.45;

varying vec2 v_canvas_pos;
varying vec4 v_modulate;

void vertex() {
	v_canvas_pos = VERTEX;
	v_modulate = COLOR;
}

// 4x4 Ordered Bayer threshold matrix in `[0.0, 1.0)` evaluated at 2x2 pixel-art blocks.
float bayer4x4(vec2 screen_px) {
	ivec2 p = ivec2(floor(screen_px * 0.5)) & ivec2(3);
	int idx = p.y * 4 + p.x;
	const float[16] m = float[16](
		 0.0 / 16.0,  8.0 / 16.0,  2.0 / 16.0, 10.0 / 16.0,
		12.0 / 16.0,  4.0 / 16.0, 14.0 / 16.0,  6.0 / 16.0,
		 3.0 / 16.0, 11.0 / 16.0,  1.0 / 16.0,  9.0 / 16.0,
		15.0 / 16.0,  7.0 / 16.0, 13.0 / 16.0,  5.0 / 16.0
	);
	return m[idx];
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	// Upper 59px wall faces, top borders (`(2,0)`, `(4,2)`, `(5,2)`, `(3,1)`, `(1,1)`), and black roof fills
	// encode their logical anchor row `wy` (`0..63`) in `v_modulate.a = (190.0 + wy) / 255.0` (`[0.745, 0.992]`).
	// Bottom 5px baseboards and all non-wall draws use `alpha = 1.0` (or `< 0.70`) and remain exempt from cutaway fade.
	if (v_modulate.a < 0.74 || v_modulate.a > 0.995) {
		COLOR = tex * v_modulate;
	} else {
		vec3 base_rgb = tex.rgb * v_modulate.rgb;
		float base_a = tex.a;

		if (fade_lobe_count <= 0) {
			COLOR = vec4(base_rgb, base_a);
		} else {
			float anchor_row = round(v_modulate.a * 255.0 - 190.0);
			float wall_bottom_y = grid_offset_y + (anchor_row + 1.0) * tile_px * wall_scale_y;

			float combined_visibility = 1.0;
			int count = min(fade_lobe_count, MAX_FADE_LOBES);
			for (int i = 0; i < count; i++) {
				// Ignore any trigger standing IN FRONT (South) of this wall (`source_bottom_y > wall_bottom_y`)!
				if (fade_lobe_source_bottom_y[i] > wall_bottom_y + 2.0) {
					continue;
				}
				vec4 lobe = fade_lobes[i];
				float dist = distance(v_canvas_pos, lobe.xy);
				float r_inner = max(1.0, lobe.z);
				float r_outer = max(r_inner + 1.0, lobe.w);
				if (dist < r_outer) {
					float t = smoothstep(r_inner, r_outer, dist);
					float lobe_vis = mix(min_cutaway_alpha, 1.0, t);
					combined_visibility = min(combined_visibility, lobe_vis);
				}
			}

			if (combined_visibility < 0.999) {
				// Blend smooth radial alpha with 4x4 Bayer ordered dither in the transition band:
				float threshold = bayer4x4(FRAGCOORD.xy);
				float dither_step = step(threshold, combined_visibility);
				float dithered_alpha = mix(min_cutaway_alpha, 1.0, dither_step);
				float final_vis = mix(
					combined_visibility,
					dithered_alpha,
					dither_strength * (1.0 - abs(combined_visibility * 2.0 - 1.0))
				);
				COLOR = vec4(base_rgb, base_a * final_vis);
			} else {
				COLOR = vec4(base_rgb, base_a);
			}
		}
	}
}
