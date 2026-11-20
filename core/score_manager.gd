extends Node

## ==============================================================================
## VINADI — SCORE & PROFILE MANAGER (AUTOLOAD: ScoreManager)
## Manages persistent player callsign, evacuation run times, and leaderboard data.
## Fully compatible with Windows desktop and Itch.io HTML5 (user:// storage).
## ==============================================================================

const PROFILE_FILE: String = "user://player_profile.json"
const SCOREBOARD_FILE: String = "user://scoreboard.json"
const DEFAULT_NAME: String = "OPERATIVE"

var player_name: String = DEFAULT_NAME
var _cached_scores: Array[Dictionary] = []


func _ready() -> void:
	load_profile()
	load_scores()


# ── Player Profile ────────────────────────────────────────────────────────────

func set_player_name(new_name: String) -> void:
	var trimmed := new_name.strip_edges()
	if trimmed.is_empty():
		player_name = DEFAULT_NAME
	else:
		# Limit length to 20 chars for UI cleanliness
		player_name = trimmed.substr(0, 20).to_upper()
	save_profile()


func get_player_name() -> String:
	if player_name.strip_edges().is_empty():
		return DEFAULT_NAME
	return player_name


func load_profile() -> void:
	if not FileAccess.file_exists(PROFILE_FILE):
		player_name = DEFAULT_NAME
		return
	var file := FileAccess.open(PROFILE_FILE, FileAccess.READ)
	if not file:
		return
	var json_str := file.get_as_text()
	file.close()

	var data = JSON.parse_string(json_str)
	if data is Dictionary and data.has("name"):
		var n: String = str(data["name"]).strip_edges()
		player_name = n if not n.is_empty() else DEFAULT_NAME


func save_profile() -> void:
	var file := FileAccess.open(PROFILE_FILE, FileAccess.WRITE)
	if not file:
		push_warning("[ScoreManager] Failed to save profile to: " + PROFILE_FILE)
		return
	var data := {
		"name": player_name,
		"updated_at": Time.get_datetime_string_from_system()
	}
	file.store_string(JSON.stringify(data, "\t"))
	file.close()


# ── Scoreboard / Leaderboard ──────────────────────────────────────────────────

func load_scores() -> Array[Dictionary]:
	if not FileAccess.file_exists(SCOREBOARD_FILE):
		_init_default_scores()
		return _cached_scores

	var file := FileAccess.open(SCOREBOARD_FILE, FileAccess.READ)
	if not file:
		_init_default_scores()
		return _cached_scores

	var json_str := file.get_as_text()
	file.close()

	var parsed = JSON.parse_string(json_str)
	if parsed is Array:
		_cached_scores.clear()
		for item in parsed:
			if item is Dictionary and item.has("time_seconds"):
				_cached_scores.append(item)
		_sort_scores()
	else:
		_init_default_scores()

	return _cached_scores


func _init_default_scores() -> void:
	_cached_scores = [
		{
			"name": "DREADCOMRADE",
			"time_seconds": 15.42,
			"status": "DECONTAMINATED",
			"date": "DEV BENCHMARK"
		},
		{
			"name": "OPERATIVE-07",
			"time_seconds": 18.20,
			"status": "DECONTAMINATED",
			"date": "SURVIVOR RECORD"
		}
	]
	save_scores()


func save_scores() -> void:
	var file := FileAccess.open(SCOREBOARD_FILE, FileAccess.WRITE)
	if not file:
		push_warning("[ScoreManager] Failed to write scoreboard file: " + SCOREBOARD_FILE)
		return
	file.store_string(JSON.stringify(_cached_scores, "\t"))
	file.close()


## Records a completion time in seconds (e.g. 17.86) and returns rank info.
func save_score(time_seconds: float, status: String = "DECONTAMINATED") -> Dictionary:
	var entry := {
		"name": get_player_name(),
		"time_seconds": snappedf(time_seconds, 0.01),
		"status": status,
		"date": Time.get_date_string_from_system()
	}

	var previous_best: float = get_best_time()

	_cached_scores.append(entry)
	_sort_scores()

	# Keep top 15 records
	if _cached_scores.size() > 15:
		_cached_scores.resize(15)

	save_scores()

	var rank: int = _cached_scores.find(entry) + 1
	var is_new_best: bool = (rank == 1) or (previous_best <= 0.0) or (time_seconds < previous_best)

	return {
		"entry": entry,
		"rank": rank,
		"is_new_best": is_new_best
	}


func get_scores() -> Array[Dictionary]:
	if _cached_scores.is_empty():
		load_scores()
	return _cached_scores


func get_best_time() -> float:
	for entry in _cached_scores:
		if entry.get("status", "") == "DECONTAMINATED":
			return float(entry.get("time_seconds", 0.0))
	return 0.0


func _sort_scores() -> void:
	# Sort by lowest time (fastest first for DECONTAMINATED)
	_cached_scores.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var time_a: float = float(a.get("time_seconds", 999.0))
		var time_b: float = float(b.get("time_seconds", 999.0))
		return time_a < time_b
	)
