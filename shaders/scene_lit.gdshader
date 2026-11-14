shader_type canvas_item;
// Lighting for the tactical view: pixels the player's light reaches keep their colour, everything else turns grey,
// dark and cool. The light comes from a mask texture (`VisionMask`: white = lit) covering the grid.
// - Floor (`sample_at_base = false`): each pixel reads the mask where it is.
// - Upright things (`sample_at_base = true`): each pixel reads the mask at its own x but on the object's ground
//   footprint (`base_y`, and `footprint_depth` further north for walls and furniture), so a
//   guard or cabinet half inside the light is lit only on that half, however tall it is drawn.
// Walls also fade where someone stands behind them (the cutaway; `RoomView` sets the lobes).
// Everything is in room pixels (the canvas the room's nodes live on). Every upright thing shares one material;
// what differs per thing is an instance uniform, set on each of its canvas items by `RoomView.light_upright`.

const int MAX_FADE_LOBES = 24;

// Cutaway: each lobe is `vec4(center_x, center_y, inner_radius_px, outer_radius_px)`.
uniform int fade_lobe_count = 0;
uniform vec4 fade_lobes[MAX_FADE_LOBES];
// For each lobe, the bottom baseline Y of its source cell. A lobe only fades walls whose bottom is at or below it
// (the trigger is behind or beside the wall, never in front).
uniform float fade_lobe_source_bottom_y[MAX_FADE_LOBES];
// The wall's bottom line; negative for things that never fade (props, pawns, the outer side walls).
instance uniform float cutaway_bottom_y = -1.0;
// Only pixels north of this line fade; the baseboard below it stays solid.
instance uniform float cutaway_solid_y = 0.0;
uniform float min_cutaway_alpha = 0.18;
uniform float dither_strength = 0.45;

// Lighting.
uniform sampler2D light_mask : filter_linear, repeat_disable;
uniform vec2 grid_origin = vec2(0.0, 0.0); // The room's top-left corner
uniform vec2 grid_size = vec2(672.0, 480.0); // Size of the whole room
uniform bool sample_at_base = false;
instance uniform float base_y = 0.0; // The thing's ground line (its feet, or the south edge of its footprint)
instance uniform float footprint_depth = 0.0; // How far the ground footprint reaches north of `base_y` (0 = a character)
uniform float front_reach = 4.0; // Walls and furniture are also lit when the floor this far in front is lit
uniform float blur_px = 2.0; // Softens the light edge
uniform vec3 lit_tint : source_color = vec3(1.0, 0.98, 0.92);
uniform float lit_boost = 1.12;
uniform vec3 shadow_tint : source_color = vec3(0.55, 0.68, 0.86);
uniform float shadow_brightness = 0.42;
uniform float shadow_desaturation = 0.85;

varying vec2 v_canvas_pos;
varying vec4 v_modulate;

void vertex() {
	v_canvas_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	v_modulate = COLOR;
}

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

float mask_at(vec2 canvas_pos) {
	vec2 uv = (canvas_pos - grid_origin) / grid_size;
	vec2 d = vec2(blur_px) / grid_size;
	float s = texture(light_mask, uv).r * 4.0;
	s += texture(light_mask, uv + vec2(d.x, 0.0)).r;
	s += texture(light_mask, uv - vec2(d.x, 0.0)).r;
	s += texture(light_mask, uv + vec2(0.0, d.y)).r;
	s += texture(light_mask, uv - vec2(0.0, d.y)).r;
	return s / 8.0;
}

float light_amount() {
	if (!sample_at_base) {
		return mask_at(v_canvas_pos);
	}
	float lit = mask_at(vec2(v_canvas_pos.x, base_y));
	if (footprint_depth > 0.0) {
		lit = max(lit, mask_at(vec2(v_canvas_pos.x, base_y + front_reach)));
		lit = max(lit, mask_at(vec2(v_canvas_pos.x, base_y - footprint_depth * 0.5)));
		lit = max(lit, mask_at(vec2(v_canvas_pos.x, base_y - footprint_depth + 1.0)));
	}
	return lit;
}

vec3 apply_light(vec3 rgb, float lit) {
	float grey = dot(rgb, vec3(0.299, 0.587, 0.114));
	vec3 shadow = mix(rgb, vec3(grey), shadow_desaturation) * shadow_tint * shadow_brightness;
	return mix(shadow, rgb * lit_tint * lit_boost, clamp(lit, 0.0, 1.0));
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	vec3 rgb = tex.rgb * v_modulate.rgb;
	float alpha = tex.a * v_modulate.a;
	if (cutaway_bottom_y >= 0.0 && v_canvas_pos.y < cutaway_solid_y) {
		if (fade_lobe_count > 0) {
			float combined_visibility = 1.0;
			int count = min(fade_lobe_count, MAX_FADE_LOBES);
			for (int i = 0; i < count; i++) {
				if (fade_lobe_source_bottom_y[i] > cutaway_bottom_y + 1.0) {
					continue;
				}
				vec4 lobe = fade_lobes[i];
				float dist = distance(v_canvas_pos, lobe.xy);
				float r_inner = max(1.0, lobe.z);
				float r_outer = max(r_inner + 1.0, lobe.w);
				if (dist < r_outer) {
					float t = smoothstep(r_inner, r_outer, dist);
					combined_visibility = min(combined_visibility, mix(min_cutaway_alpha, 1.0, t));
				}
			}
			if (combined_visibility < 0.999) {
				float dither_step = step(bayer4x4(FRAGCOORD.xy), combined_visibility);
				float dithered_alpha = mix(min_cutaway_alpha, 1.0, dither_step);
				alpha *= mix(
					combined_visibility,
					dithered_alpha,
					dither_strength * (1.0 - abs(combined_visibility * 2.0 - 1.0))
				);
			}
		}
	}
	COLOR = vec4(apply_light(rgb, light_amount()), alpha);
}
