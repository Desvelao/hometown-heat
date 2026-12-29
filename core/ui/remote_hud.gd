class_name RemoteHud
extends CanvasLayer
## The overlay while the player remote-controls an RC car or a drone: battery and signal bars, what the buttons do,
## and static when the signal is weak. Drawn by code; the scene feeds it every frame.

var kind := "rc"
var battery := 1.0 ## 0..1
var signal_level := 1.0 ## 0..1
var hint := ""
var rounds := -1 ## gun rounds left, -1: no gun
var bombs := -1 ## bombs left, -1: no dropper
var _panel: Control


func _init() -> void:
	layer = 6


func _ready() -> void:
	_panel = Control.new()
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.draw.connect(_draw_panel)
	add_child(_panel)


func update_levels(p_battery: float, p_signal: float) -> void:
	battery = p_battery
	signal_level = p_signal
	if _panel != null:
		_panel.queue_redraw()


func _draw_panel() -> void:
	var size := _panel.size
	var font := ThemeDB.fallback_font
	# Static grows as the signal fades.
	var noise := clampf(1.0 - signal_level * 1.6, 0.0, 1.0)
	if noise > 0.0:
		var rng := RandomNumberGenerator.new()
		rng.seed = Engine.get_physics_frames()
		for i in int(noise * 90.0):
			var y := rng.randf() * size.y
			_panel.draw_rect(Rect2(0.0, y, size.x, rng.randf_range(1.0, 4.0)), Color(1, 1, 1, rng.randf() * 0.35 * noise))
	var title := "RC CAR" if kind == "rc" else "DRONE"
	var x := size.x * 0.5 - 150.0
	_panel.draw_string(font, Vector2(x, 38.0), tr(title), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color("#ffd400"))
	_bar(Vector2(x, 50.0), "BATTERY", battery, Color("#2fb45a") if battery > 0.25 else Color("#ff2d55"))
	_bar(Vector2(x, 76.0), "SIGNAL", signal_level, Color("#1e90ff") if signal_level > 0.3 else Color("#ff2d55"))
	var ammo: Array[String] = []
	if rounds >= 0:
		ammo.append(tr("ROUNDS %d") % rounds)
	if bombs >= 0:
		ammo.append(tr("BOMBS %d") % bombs)
	if not ammo.is_empty():
		_panel.draw_string(font, Vector2(x, 112.0), "   ".join(ammo), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color("#ffd400"))
	if hint != "":
		_panel.draw_string(font, Vector2(x, 112.0 if ammo.is_empty() else 136.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)


func _bar(at: Vector2, label: String, fraction: float, color: Color) -> void:
	var font := ThemeDB.fallback_font
	_panel.draw_string(font, at + Vector2(0, 14), tr(label), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
	var bar := Rect2(at + Vector2(80, 2), Vector2(220, 14))
	_panel.draw_rect(bar, Color(0, 0, 0, 0.6))
	_panel.draw_rect(Rect2(bar.position, Vector2(bar.size.x * clampf(fraction, 0.0, 1.0), bar.size.y)), color)
	_panel.draw_rect(bar, Color.WHITE, false, 1.5)
