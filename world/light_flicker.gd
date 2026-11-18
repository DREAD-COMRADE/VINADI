extends Light3D

@export var min_energy: float = 0.4
@export var max_energy: float = 3.8
@export var flicker_chance: float = 0.12
@export var audio_player_path: NodePath = ""

var _base_energy: float = 3.5
var _noise_timer: float = 0.0

func _ready() -> void:
	_base_energy = light_energy

func _process(delta: float) -> void:
	_noise_timer += delta * 18.0
	if randf() < flicker_chance:
		# Occasional sudden drop / stutter
		if randf() < 0.3:
			light_energy = min_energy * randf_range(0.2, 0.8)
		else:
			light_energy = _base_energy * randf_range(0.65, 1.15)
	else:
		# Subtle hum oscillation
		light_energy = _base_energy + sin(_noise_timer) * 0.15
