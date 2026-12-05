shader_type canvas_item;
// Burning tiles flicker (`RoomOverlay`): each tile's alpha swings around `base_alpha`, out of step with its
// neighbours, from `TIME`, so nothing redraws.

uniform float tile_px = 32.0;
uniform float base_alpha = 0.30;
uniform float swing = 0.10;
uniform float speed = 9.0;

varying vec2 v_local;

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	vec2 cell = floor(v_local / tile_px);
	COLOR.a *= base_alpha + swing * sin(TIME * speed + cell.x * 3.0 + cell.y);
}
