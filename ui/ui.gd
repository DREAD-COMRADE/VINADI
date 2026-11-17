extends CanvasLayer
class_name VINADI_UI

## ==============================================================================
## VINADI — HUD CONTROLLER
## Minimal cinematic industrial 2D HUD.
## Displays countdown, objective, contamination/filter integrity, boost sprint bar, hints, & crosshair.
## Does NOT run an internal duplicate timer: driven purely via clean API methods.
## ==============================================================================

signal contamination_depleted
signal contamination_changed(new_value: float)

# ── Configurable In Inspector ────────────────────────────────────────────────
@export_group("Objective Settings")
@export var objective_heading_text: String = "OBJECTIVE"
@export var objective_body_text: String = "EVACUATE TO DECONTAMINATION CHAMBER"

@export_group("Contamination Settings")
## Seconds to drain from 100% to 0% under normal passive conditions
@export var normal_drain_duration: float = 25.0
## Instant percentage penalty applied per hazard hit (e.g. 15.0 = -15%)
@export var default_hazard_penalty: float = 15.0
## Critical threshold where bar turns urgent emergency red
@export var critical_contamination_threshold: float = 25.0

@export_group("Timer Settings")
## Time threshold below which digits turn emergency red
@export var timer_emergency_threshold: float = 5.0

@export_group("Visual Overrides (Leave override false to use your Theme/Inspector styling)")
## When enabled, overrides the progress bar fill color via code. Keep false to use your custom Theme styles!
@export var override_progress_bar_colors: bool = false
@export var normal_timer_color: Color = Color.WHITE
@export var emergency_timer_color: Color = Color(1.0, 0.18, 0.18)
@export var normal_bar_color: Color = Color(0.24, 0.65, 1.0, 0.95)
@export var emergency_bar_color: Color = Color(1.0, 0.18, 0.18, 0.95)

# ── Node References ──────────────────────────────────────────────────────────
@onready var hud_container: Control = $HUDContainer

# Objective
var objective_heading: Label
var objective_label: Label

# Countdown
var timer_digits: Label
var timer_bar: ProgressBar

# Contamination / Filter Integrity
var mask_icon: TextureRect
var contamination_bar: ProgressBar
var contamination_percent_label: Label

# Boost Sprint
var sprint_icon: TextureRect
var boost_panel: Control
var boost_bar: ProgressBar
var boost_status_label: Label
var boost_percent_label: Label

# Movement Hints
var hints_group: Control
var hint_sprint: Label
var hint_jump: Label
var hint_slide: Label
var hint_boost: Label

# Crosshair
var crosshair_dot: ColorRect

# ── Runtime State ────────────────────────────────────────────────────────────
## Current contamination tolerance / filter integrity (0.0 to 100.0)
var current_contamination: float = 100.0
var _is_depleted: bool = false
var _contam_fill_style: StyleBoxFlat
var _timer_fill_style: StyleBoxFlat


func _resolve_ui_node(node_name: String) -> Node:
	var n: Node = get_node_or_null("%" + node_name)
	if n: return n
	if owner:
		n = owner.get_node_or_null("%" + node_name)
		if n: return n
	return find_child(node_name, true, false)


func _bind_ui_nodes() -> void:
	if not objective_heading: objective_heading = _resolve_ui_node("ObjectiveHeading") as Label
	if not objective_label: objective_label = _resolve_ui_node("ObjectiveLabel") as Label

	if not timer_digits: timer_digits = _resolve_ui_node("TimerDigits") as Label
	if not timer_bar: timer_bar = _resolve_ui_node("TimerBar") as ProgressBar

	if not mask_icon: mask_icon = _resolve_ui_node("MaskIcon") as TextureRect
	if not contamination_bar: contamination_bar = _resolve_ui_node("ContaminationBar") as ProgressBar
	if not contamination_percent_label: contamination_percent_label = _resolve_ui_node("ContaminationPercentLabel") as Label

	if not sprint_icon: sprint_icon = _resolve_ui_node("SprintIcon") as TextureRect
	if not boost_panel: boost_panel = _resolve_ui_node("BoostPanel") as Control
	if not boost_bar: boost_bar = _resolve_ui_node("BoostBar") as ProgressBar
	if not boost_status_label: boost_status_label = _resolve_ui_node("BoostStatusLabel") as Label
	if not boost_percent_label: boost_percent_label = _resolve_ui_node("BoostPercentLabel") as Label

	if not hints_group: hints_group = _resolve_ui_node("MovementHints") as Control
	if not hint_sprint: hint_sprint = _resolve_ui_node("HintSprint") as Label
	if not hint_jump: hint_jump = _resolve_ui_node("HintJump") as Label
	if not hint_slide: hint_slide = _resolve_ui_node("HintSlide") as Label
	if not hint_boost: hint_boost = _resolve_ui_node("HintBoost") as Label

	if not crosshair_dot: crosshair_dot = _resolve_ui_node("CrosshairDot") as ColorRect


func _ready() -> void:
	add_to_group("hud")
	_bind_ui_nodes()
	_init_styles()
	apply_objective(objective_heading_text, objective_body_text)
	set_contamination(100.0)
	set_countdown(20.0, 20.0)
	set_boost(100.0, 100.0, false, true, 0.0)


func _init_styles() -> void:
	if override_progress_bar_colors:
		if contamination_bar:
			var fill: StyleBox = contamination_bar.get_theme_stylebox("fill")
			if fill is StyleBoxFlat:
				_contam_fill_style = fill.duplicate()
				contamination_bar.add_theme_stylebox_override("fill", _contam_fill_style)

		if timer_bar:
			var t_fill: StyleBox = timer_bar.get_theme_stylebox("fill")
			if t_fill is StyleBoxFlat:
				_timer_fill_style = t_fill.duplicate()
				timer_bar.add_theme_stylebox_override("fill", _timer_fill_style)


func _process(_delta: float) -> void:
	# Fallback auto-sync if game_ui is not running or present
	if get_tree().get_nodes_in_group("game_ui").is_empty():
		_auto_sync_boost()


func _auto_sync_boost() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	var player: Node = players[0]
	var energy: float = float(player.call("get_boost_energy")) if player.has_method("get_boost_energy") else 100.0
	var max_energy: float = float(player.call("get_boost_max_energy")) if player.has_method("get_boost_max_energy") else 100.0
	var is_active: bool = bool(player.call("is_boost_active")) if player.has_method("is_boost_active") else false
	var can_boost: bool = bool(player.call("can_activate_boost")) if player.has_method("can_activate_boost") else true
	var cooldown: float = float(player.call("get_boost_cooldown")) if player.has_method("get_boost_cooldown") else 0.0
	set_boost(energy, max_energy, is_active, can_boost, cooldown)


# ==============================================================================
# PUBLIC INTERFACE — BOOST SPRINT
# ==============================================================================

## Updates the boost sprint bar & status readout.
## Uses the clean theme progress bar (white fill) and Rajdhani typography.
func set_boost(
	current_energy: float,
	max_energy: float = 100.0,
	is_active: bool = false,
	can_boost: bool = true,
	cooldown: float = 0.0
) -> void:
	if not boost_bar:
		_bind_ui_nodes()

	var energy_clamped := clampf(current_energy, 0.0, max_energy)
	var pct := int(round((energy_clamped / maxf(max_energy, 1.0)) * 100.0))

	if boost_bar:
		boost_bar.max_value = max_energy
		boost_bar.value = energy_clamped

	if boost_percent_label:
		boost_percent_label.text = "%d%%" % pct

	if sprint_icon:
		if not can_boost:
			sprint_icon.modulate = Color(1.0, 1.0, 1.0, 0.45)
		else:
			sprint_icon.modulate = Color(1.0, 1.0, 1.0, 0.95)

	if boost_status_label:
		if is_active:
			boost_status_label.text = "BOOSTING"
		elif not can_boost:
			if cooldown > 0.0:
				boost_status_label.text = "COOLING"
			else:
				boost_status_label.text = "EXHAUSTED"
		else:
			boost_status_label.text = "BOOST"


# ==============================================================================
# PUBLIC INTERFACE — COUNTDOWN
# ==============================================================================

## Updates the countdown timer display.
## time_remaining: current seconds (e.g. 13.45)
## max_time: total / initial duration for progress bar ratio (defaults to 20.0)
func set_countdown(time_remaining: float, max_time: float = 20.0) -> void:
	if not timer_digits:
		_bind_ui_nodes()

	var t: float = max(0.0, time_remaining)

	if timer_digits:
		timer_digits.text = "%05.2f SEC" % t
		if t <= timer_emergency_threshold and t > 0.0:
			timer_digits.modulate = emergency_timer_color
		else:
			timer_digits.modulate = normal_timer_color

	if timer_bar:
		timer_bar.max_value = max_time
		timer_bar.value = t
		if override_progress_bar_colors and _timer_fill_style:
			_timer_fill_style.bg_color = emergency_bar_color if t <= timer_emergency_threshold else normal_bar_color


# ==============================================================================
# PUBLIC INTERFACE — CONTAMINATION / FILTER INTEGRITY
# ==============================================================================

## Sets the exact contamination percentage (clamped 0 to 100).
func set_contamination(value_percent: float) -> void:
	if not contamination_bar:
		_bind_ui_nodes()

	var clamped_val: float = clamp(value_percent, 0.0, 100.0)
	current_contamination = clamped_val

	if contamination_bar:
		contamination_bar.value = clamped_val

	if contamination_percent_label:
		contamination_percent_label.text = "%d%%" % int(round(clamped_val))

	# Urgency color modulation
	var is_critical: bool = clamped_val <= critical_contamination_threshold

	if override_progress_bar_colors and _contam_fill_style:
		var active_color: Color = emergency_bar_color if is_critical else normal_bar_color
		_contam_fill_style.bg_color = active_color

	if mask_icon:
		mask_icon.modulate = emergency_timer_color if is_critical else Color.WHITE

	emit_signal("contamination_changed", clamped_val)

	if clamped_val <= 0.0 and not _is_depleted:
		_is_depleted = true
		emit_signal("contamination_depleted")
	elif clamped_val > 0.0:
		_is_depleted = false


## Passive tick update: call each frame from gameplay/player controller.
## Drains 100% over normal_drain_duration seconds.
func apply_passive_drain(delta: float) -> void:
	if normal_drain_duration <= 0.0:
		return
	var drain_per_sec: float = 100.0 / normal_drain_duration
	set_contamination(current_contamination - (drain_per_sec * delta))


## Applies an immediate penalty when touching a hazard zone.
## penalty_percent: if <= 0, uses default_hazard_penalty.
func apply_hazard_penalty(penalty_percent: float = -1.0) -> void:
	var penalty: float = default_hazard_penalty if penalty_percent <= 0.0 else penalty_percent
	set_contamination(current_contamination - penalty)


## Returns current contamination tolerance percentage.
func get_contamination() -> float:
	return current_contamination


## Returns true if tolerance has hit 0%.
func is_depleted() -> bool:
	return _is_depleted


# ==============================================================================
# PUBLIC INTERFACE — OBJECTIVE
# ==============================================================================

func apply_objective(heading: String, body: String) -> void:
	if not objective_heading:
		_bind_ui_nodes()
	if objective_heading:
		objective_heading.text = heading
	if objective_label:
		objective_label.text = body


# ==============================================================================
# PUBLIC INTERFACE — MOVEMENT HINTS
# ==============================================================================

func set_hints_visible(is_shown: bool) -> void:
	if not hints_group:
		_bind_ui_nodes()
	if hints_group:
		hints_group.visible = is_shown


func update_hints(sprint_text: String = "", jump_text: String = "", slide_text: String = "") -> void:
	if not hint_sprint:
		_bind_ui_nodes()
	if hint_sprint and not sprint_text.is_empty():
		hint_sprint.text = sprint_text
	if hint_jump and not jump_text.is_empty():
		hint_jump.text = jump_text
	if hint_slide and not slide_text.is_empty():
		hint_slide.text = slide_text


# ==============================================================================
# PUBLIC INTERFACE — CROSSHAIR
# ==============================================================================

func set_crosshair_visible(is_shown: bool) -> void:
	if not crosshair_dot:
		_bind_ui_nodes()
	if crosshair_dot:
		crosshair_dot.visible = is_shown


func set_crosshair_size(pixels: Vector2) -> void:
	if not crosshair_dot:
		_bind_ui_nodes()
	if crosshair_dot:
		crosshair_dot.custom_minimum_size = pixels
		crosshair_dot.size = pixels
		# Keep perfectly centered around anchor (0.5, 0.5)
		crosshair_dot.offset_left = -pixels.x * 0.5
		crosshair_dot.offset_top = -pixels.y * 0.5
		crosshair_dot.offset_right = pixels.x * 0.5
		crosshair_dot.offset_bottom = pixels.y * 0.5
