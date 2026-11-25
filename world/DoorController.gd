extends Node3D
class_name TimedChamberDoor

signal door_fully_closed

## Assign the node that should move as the door (usually a MeshInstance3D
## or a Node3D containing the door mesh). If left empty, this node moves.
@export_group("Door")
@export var door_to_move: Node3D

@export_group("Door Y Positions")
## Initial open position Y coordinate (local space).
@export var start_position_y: float = 3.167
## Fully closed position Y coordinate (local space).
@export var end_position_y: float = -0.005

@export_group("Countdown")
## Total countdown duration for the game.
@export_range(1.0, 300.0, 0.5)
var game_duration: float = 20.0

## Number of seconds remaining when the door starts closing.
@export_range(1.0, 30.0, 0.5)
var close_start_seconds_remaining: float = 6.0

## Number of seconds remaining when the door must be completely closed.
@export_range(0.0, 10.0, 0.5)
var fully_closed_seconds_remaining: float = 1.0

@export_group("Animation")
## Optional smoothing. 1.0 = linear, values above 1 keep it open longer
## then accelerate toward the end.
@export_range(0.5, 3.0, 0.1)
var closing_ease: float = 1.5

var _elapsed: float = 0.0
var _open_position: Vector3
var _closed_position: Vector3
var _force_start_position: Vector3
var _is_closed: bool = false
var _force_closing: bool = false
var _force_close_timer: float = 0.0
const FORCE_CLOSE_DURATION: float = 1.6
var _game_ui: Node = null


func _ready() -> void:
	add_to_group("chamber_door")
	if door_to_move == null:
		door_to_move = self

	# Set the exact open position using start_position_y on Y axis
	door_to_move.position.y = start_position_y
	_open_position = door_to_move.position
	_force_start_position = _open_position

	# Calculate closed position keeping X and Z unchanged, only changing Y
	_closed_position = _open_position
	_closed_position.y = end_position_y

	# Try to find GameUI to synchronize with the official match timer
	call_deferred("_find_game_ui")

	if fully_closed_seconds_remaining >= close_start_seconds_remaining:
		push_warning(
			"Door: fully_closed_seconds_remaining should be less than "
			+ "close_start_seconds_remaining."
		)


func _find_game_ui() -> void:
	var guis := get_tree().get_nodes_in_group("game_ui")
	if guis.size() > 0:
		_game_ui = guis[0]


func is_door_closed() -> bool:
	return _is_closed


func is_door_closing() -> bool:
	if _is_closed:
		return false
	if _force_closing:
		return true
	if _game_ui and is_instance_valid(_game_ui) and _game_ui.get("disable_timer"):
		return false
	var seconds_remaining := game_duration - _elapsed
	return seconds_remaining <= close_start_seconds_remaining


func close_door_now() -> void:
	if _is_closed or _force_closing or is_door_closing():
		return
	_force_start_position = door_to_move.position if door_to_move else _open_position
	_force_closing = true
	_force_close_timer = 0.0


## Call this from the game's countdown if you already have one.
## Pass the elapsed time since the countdown began.
func set_elapsed_time(seconds_elapsed: float) -> void:
	_elapsed = clampf(seconds_elapsed, 0.0, game_duration)
	_update_door()


func _process(delta: float) -> void:
	if _force_closing:
		if not _is_closed:
			_force_close_timer += delta
			var prog := clampf(_force_close_timer / FORCE_CLOSE_DURATION, 0.0, 1.0)
			var eased := pow(prog, closing_ease)
			door_to_move.position = _force_start_position.lerp(_closed_position, eased)
			if prog >= 1.0:
				door_to_move.position = _closed_position
				_is_closed = true
				door_fully_closed.emit()
		return

	if _game_ui and is_instance_valid(_game_ui):
		if _game_ui.get("disable_timer"):
			_elapsed = 0.0
			_update_door()
			return
		var total_t: float = float(_game_ui.get("total_time"))
		var rem_t: float = float(_game_ui.get("time_remaining"))
		game_duration = total_t
		_elapsed = maxf(0.0, total_t - rem_t)
	else:
		_elapsed = minf(_elapsed + delta, game_duration)
	
	_update_door()


func reset_door() -> void:
	_is_closed = false
	_force_closing = false
	_force_close_timer = 0.0
	_elapsed = 0.0
	if door_to_move:
		door_to_move.position = _open_position
	_force_start_position = _open_position


func _update_door() -> void:
	if _is_closed:
		return

	var seconds_remaining := game_duration - _elapsed

	if seconds_remaining > close_start_seconds_remaining:
		door_to_move.position = _open_position
		return

	var closing_duration := (
		close_start_seconds_remaining - fully_closed_seconds_remaining
	)

	if closing_duration <= 0.0:
		door_to_move.position = _closed_position
		_is_closed = true
		door_fully_closed.emit()
		return

	var progress := (
		close_start_seconds_remaining - seconds_remaining
	) / closing_duration
	progress = clampf(progress, 0.0, 1.0)

	# Ease the movement so it starts gently and finishes by the final second.
	var eased_progress := pow(progress, closing_ease)
	door_to_move.position = _open_position.lerp(
		_closed_position,
		eased_progress
	)

	if seconds_remaining <= fully_closed_seconds_remaining:
		door_to_move.position = _closed_position
		_is_closed = true
		door_fully_closed.emit()
