extends RefCounted
## One physics tick of intent, shared by the human controls and the route test.
var move := Vector2.ZERO # forward and right
var look := Vector2.ZERO # yaw and pitch, in radians
var sprint := false
var shoot := false
# A neutral server tick caused by packet loss isn't a physical release.
var synthetic := false
var aim := false
var peek := false
var reload := false
var interact := false
var jump := false
var crouch := false
var switch_to := 0 # -1 cycles through owned guns, positive IDs select

func sample_held() -> void:
	var ahead := Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	var back := Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	move.x = float(ahead) - float(back)
	move.y = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
	look.x += (float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT))) * 0.037
	sprint = Input.is_key_pressed(KEY_SHIFT)
	shoot = shoot or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) or Input.is_key_pressed(KEY_CTRL)
