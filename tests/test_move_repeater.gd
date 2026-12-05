extends GutTest
## `MoveRepeater`: when a held direction key steps again (stealth.md, Time).

const DELAY: float = 0.3
const INTERVAL: float = 0.25

var repeater: MoveRepeater


func before_each() -> void:
	repeater = MoveRepeater.new(DELAY, INTERVAL)


func test_a_tap_gives_no_repeat() -> void:
	repeater.press(Vector2i.RIGHT)
	repeater.release(Vector2i.RIGHT)
	assert_eq(repeater.advance(5.0), Vector2i.ZERO, "Released before the delay: nothing more")


func test_a_hold_repeats_after_the_delay_then_at_the_interval() -> void:
	repeater.press(Vector2i.RIGHT)
	assert_eq(repeater.advance(DELAY - 0.01), Vector2i.ZERO, "Not before the delay")
	assert_eq(repeater.advance(0.02), Vector2i.RIGHT, "Then a step")
	assert_eq(repeater.advance(INTERVAL - 0.01), Vector2i.ZERO, "Not before the interval")
	assert_eq(repeater.advance(0.02), Vector2i.RIGHT, "Then another")


func test_a_long_frame_gives_one_step_not_a_burst() -> void:
	repeater.press(Vector2i.RIGHT)
	assert_eq(repeater.advance(3.0), Vector2i.RIGHT, "One step")
	assert_eq(repeater.advance(0.0), Vector2i.ZERO, "And no catching up")


func test_the_last_key_wins_and_its_release_falls_back() -> void:
	repeater.press(Vector2i.UP)
	repeater.press(Vector2i.RIGHT)
	assert_eq(repeater.advance(INTERVAL + 0.01), Vector2i.RIGHT, "The key pressed last, in step with the walk")
	repeater.release(Vector2i.RIGHT)
	assert_eq(repeater.advance(INTERVAL + 0.01), Vector2i.UP, "Back to the key still down")


func test_cancel_needs_a_fresh_press() -> void:
	repeater.press(Vector2i.RIGHT)
	repeater.cancel()
	assert_eq(repeater.advance(5.0), Vector2i.ZERO, "Stopped though the key is down")
	repeater.press(Vector2i.RIGHT)
	assert_eq(repeater.advance(DELAY + 0.01), Vector2i.RIGHT, "A new press walks again")
