extends RefCounted

## ==============================================================================
## VINADI — CROSS-PLATFORM TOUCH & MOBILE DETECTION HELPER
## Detects native Android/iOS, mobile Web browsers (itch.io on Android/iOS),
## and hybrid touchscreens dynamically at runtime.
## ==============================================================================

static var force_touch_ui: bool = false
static var _runtime_touch_detected: bool = false
static var _web_touch_checked: bool = false
static var _web_has_touch: bool = false


static func notify_screen_touch() -> void:
	_runtime_touch_detected = true


static func is_mobile_web() -> bool:
	if not OS.has_feature("web"):
		return false
	if OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return true
	if DisplayServer.is_touchscreen_available():
		return true
	if not _web_touch_checked:
		_web_touch_checked = true
		var js_res = JavaScriptBridge.eval(
			"Boolean(('ontouchstart' in window) || (navigator.maxTouchPoints > 0) || /Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent))",
			true
		)
		_web_has_touch = bool(js_res)
	return _web_has_touch


static func is_touch_active() -> bool:
	if force_touch_ui or _runtime_touch_detected:
		return true
	if OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("mobile"):
		return true
	if is_mobile_web():
		return true
	return false
