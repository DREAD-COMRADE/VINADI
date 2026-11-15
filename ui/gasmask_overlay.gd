extends CanvasLayer
class_name GasmaskOverlay

# ==============================================================================
# GAS MASK OVERLAY & LENS EFFECTS
# - Gas mask frame overlay with seamless edge-wrapping (no border bleeding)
# - Curved glass visor lens effect (curved distortion, optical reflections, scratches)
# - Adjustable in Inspector or toggled at runtime
# ==============================================================================

@export_group("Overlay Settings")
@export var overlay_enabled: bool = true:
	set(val):
		overlay_enabled = val
		visible = overlay_enabled

@export var overlay_texture: Texture2D:
	set(val):
		overlay_texture = val
		if _mask_rect:
			_mask_rect.texture = overlay_texture

@export_group("Breathing / Head Sway")
## Subtle motion of the mask frame synced with player movement / breathing
@export var enable_breathing_sway: bool = true
@export var sway_intensity: float = 2.5
@export var sway_speed: float = 1.6

@export_group("Lens Shader Settings")
@export var lens_effect_enabled: bool = true:
	set(val):
		lens_effect_enabled = val
		if _lens_rect:
			_lens_rect.visible = lens_effect_enabled

@export_range(0.0, 0.4) var lens_distortion: float = 0.14:
	set(val):
		lens_distortion = val
		_update_shader_param("lens_distortion", lens_distortion)

@export_range(0.0, 0.05) var chromatic_aberration: float = 0.015:
	set(val):
		chromatic_aberration = val
		_update_shader_param("chromatic_aberration", chromatic_aberration)

@export_range(0.0, 2.0) var vignette_intensity: float = 0.7:
	set(val):
		vignette_intensity = val
		_update_shader_param("vignette_intensity", vignette_intensity)

@export_range(0.0, 1.0) var glass_reflection_strength: float = 0.28:
	set(val):
		glass_reflection_strength = val
		_update_shader_param("glass_reflection_strength", glass_reflection_strength)

@export_range(0.0, 1.0) var scratch_intensity: float = 0.35:
	set(val):
		scratch_intensity = val
		_update_shader_param("scratch_intensity", scratch_intensity)

@export var lens_tint: Color = Color(0.88, 0.95, 0.98, 1.0):
	set(val):
		lens_tint = val
		_update_shader_param("lens_tint", lens_tint)

# Child Node references
@onready var _lens_rect: ColorRect = %LensDistortion
@onready var _mask_rect: TextureRect = %MaskOverlay

var _sway_time: float = 0.0
var _shader_mat: ShaderMaterial

# Base frame size with bleed overscan (so swaying never reveals border gaps)
const OVERSCAN: float = 16.0


func _ready() -> void:
	add_to_group("gasmask_overlay")
	visible = overlay_enabled
	
	if _lens_rect and _lens_rect.material is ShaderMaterial:
		_shader_mat = _lens_rect.material as ShaderMaterial
		_update_all_shader_params()
	
	if _mask_rect and overlay_texture:
		_mask_rect.texture = overlay_texture


func _process(delta: float) -> void:
	if not overlay_enabled:
		return
		
	# Apply gentle breathing sway within the overscan margin
	if enable_breathing_sway and _mask_rect:
		_sway_time += delta * sway_speed
		var offset_x = sin(_sway_time * 0.5) * (sway_intensity * 0.5)
		var offset_y = sin(_sway_time) * sway_intensity
		
		# Keep overscan anchors and add dynamic sway
		_mask_rect.offset_left = -OVERSCAN + offset_x
		_mask_rect.offset_top = -OVERSCAN + offset_y
		_mask_rect.offset_right = OVERSCAN + offset_x
		_mask_rect.offset_bottom = OVERSCAN + offset_y
		
		# Dynamic subtle breath condensation cycle
		var breath_fog = clampf((sin(_sway_time) + 1.0) * 0.5 * 0.18, 0.0, 1.0)
		_update_shader_param("condensation_breath", breath_fog)


func _update_shader_param(param_name: String, value: Variant) -> void:
	if _shader_mat:
		_shader_mat.set_shader_parameter(param_name, value)


func _update_all_shader_params() -> void:
	_update_shader_param("lens_distortion", lens_distortion)
	_update_shader_param("chromatic_aberration", chromatic_aberration)
	_update_shader_param("vignette_intensity", vignette_intensity)
	_update_shader_param("glass_reflection_strength", glass_reflection_strength)
	_update_shader_param("scratch_intensity", scratch_intensity)
	_update_shader_param("lens_tint", lens_tint)
