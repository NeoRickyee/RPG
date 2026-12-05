shader_type canvas_item;
// The ripples on her scent ring (`RoomOverlay`): rings running out from her like on a pond, or in toward her while
// someone follows her scent (`inward`). `flash` (1 to 0) makes the inward rings stronger for a moment after a
// pickup. The node draws one square over the ring; this draws the rings in it from `TIME`, so nothing redraws.

uniform vec2 center_px = vec2(0.0);
uniform float radius_px = 64.0;
uniform bool inward = false;
uniform float flash = 0.0;
uniform float period_sec = 2.4; // How long a ripple takes to cross the ring
uniform int ripples = 3; // How many are on it at once

varying vec2 v_local;

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	float d = distance(v_local, center_px);
	vec4 result = vec4(0.0);
	for (int i = 0; i < ripples; i++) {
		float phase = fract(TIME / period_sec + float(i) / float(ripples));
		float r = inward ? radius_px * (1.0 - phase) : radius_px * phase;
		float width = inward ? 1.8 + 1.6 * flash : 1.2;
		vec4 c = inward
			? vec4(1.0, 0.42, 0.74, (0.30 + 0.45 * flash) * (0.35 + 0.65 * phase))
			: vec4(1.0, 0.62, 0.86, 0.28 * (1.0 - phase));
		float a = c.a * (1.0 - smoothstep(width * 0.5, width * 0.5 + 1.0, abs(d - r)));
		if (a > result.a) {
			result = vec4(c.rgb, a);
		}
	}
	COLOR = result;
}
