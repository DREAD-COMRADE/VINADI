extends Node

## ==============================================================================
## VINADI — SCORE & PROFILE MANAGER (AUTOLOAD: ScoreManager)
## Manages persistent player callsign, evacuation run times, and leaderboard data.
## Fully compatible with:
##   1. Itch.io HTML5 / WebGL builds (CORS & HTTPS supported)
##   2. Standalone desktop builds (Windows, macOS, Linux)
##   3. Offline mode (transparently falls back to persistent local storage)
## ==============================================================================

signal scores_updated
signal online_sync_completed(success: bool, is_online: bool)

const PROFILE_FILE: String = "user://player_profile.json"
const SCOREBOARD_FILE: String = "user://scoreboard.json"
const DEFAULT_NAME: String = ""
const FALLBACK_NAME: String = "OPR"

enum BackendType { NONE, LEADERBOARD_CREATOR, DREAMLO }
var backend_type: BackendType = BackendType.NONE

# ── Online Leaderboard Configuration ──────────────────────────────────────────
var online_enabled: bool = false
var leaderboard_public_key: String = ""
var leaderboard_secret_key: String = ""
var custom_api_base_url: String = "https://leaderboard.danq.me/api/v1"

var player_name: String = ""
var is_locked: bool = false
var has_won: bool = false
var _cached_scores: Array[Dictionary] = []
var _is_fetching_online: bool = false
var _fetch_http: HTTPRequest = null
var _submit_http: HTTPRequest = null


func _ready() -> void:
	_init_http_nodes()
	configure_dreamlo("6b0075668f40c125b076169c", "UFPs4cIP9EOoNlHZy39gYgszvt3bF9-kiCLhYkBE8mtw")
	load_profile()
	load_scores()


func _init_http_nodes() -> void:
	_fetch_http = HTTPRequest.new()
	_fetch_http.name = "ScoreFetchHTTP"
	_fetch_http.timeout = 6.0
	add_child(_fetch_http)
	_fetch_http.request_completed.connect(_on_fetch_request_completed)

	_submit_http = HTTPRequest.new()
	_submit_http.name = "ScoreSubmitHTTP"
	_submit_http.timeout = 6.0
	add_child(_submit_http)
	_submit_http.request_completed.connect(_on_submit_request_completed)


# ── Player Profile (3-Letter Arcade Operative Tag) ───────────────────────────

static func clean_tag(raw: String) -> String:
	var clean := ""
	for c in raw.to_upper():
		if (c >= "A" and c <= "Z") or (c >= "0" and c <= "9"):
			clean += c
			if clean.length() == 3:
				break
	return clean


func set_player_name(new_name: String) -> void:
	if is_locked and not player_name.is_empty():
		return
	player_name = new_name.strip_edges().left(20)
	save_profile()


func get_player_name() -> String:
	return player_name


func is_profile_locked() -> bool:
	return is_locked and not player_name.is_empty()


func lock_profile() -> void:
	if not player_name.is_empty():
		is_locked = true
		save_profile()


func reset_profile() -> void:
	player_name = ""
	is_locked = false
	has_won = false
	save_profile()


func mark_game_won() -> void:
	has_won = true
	save_profile()


## Returns player name for Dreamlo/display; falls back to "OPR" if empty.
func get_effective_player_name() -> String:
	var n := player_name.strip_edges()
	if not n.is_empty():
		return n
	return FALLBACK_NAME


func load_profile() -> void:
	player_name = ""
	is_locked = false
	has_won = false
	if not FileAccess.file_exists(PROFILE_FILE):
		return
	var file := FileAccess.open(PROFILE_FILE, FileAccess.READ)
	if not file:
		return
	var json_str := file.get_as_text()
	file.close()

	var data = JSON.parse_string(json_str)
	if data is Dictionary:
		if data.has("name"):
			player_name = str(data["name"]).strip_edges().left(20)
		if data.has("locked"):
			is_locked = bool(data["locked"])
		if data.has("has_won"):
			has_won = bool(data["has_won"])


func save_profile() -> void:
	var file := FileAccess.open(PROFILE_FILE, FileAccess.WRITE)
	if not file:
		return
	var data := {
		"name": player_name,
		"locked": is_locked,
		"has_won": has_won,
		"updated_at": Time.get_datetime_string_from_system()
	}
	file.store_string(JSON.stringify(data, "\t"))
	file.close()


# ── Scoreboard Management ─────────────────────────────────────────────────────

func load_scores() -> Array[Dictionary]:
	_cached_scores.clear()
	if not FileAccess.file_exists(SCOREBOARD_FILE):
		return _cached_scores

	var file := FileAccess.open(SCOREBOARD_FILE, FileAccess.READ)
	if not file:
		return _cached_scores

	var json_str := file.get_as_text()
	file.close()

	var parsed = JSON.parse_string(json_str)
	if parsed is Array:
		for item in parsed:
			if item is Dictionary and item.has("time_seconds"):
				_cached_scores.append(item)
		_sort_scores()

	return _cached_scores


func save_scores() -> void:
	var file := FileAccess.open(SCOREBOARD_FILE, FileAccess.WRITE)
	if not file:
		return
	file.store_string(JSON.stringify(_cached_scores, "\t"))
	file.close()


## Saves a completed evacuation run (one best time per operative)
func save_score(time_seconds: float, status: String = "DECONTAMINATED") -> Dictionary:
	var entry_name: String = get_effective_player_name()
	var rounded_time: float = snappedf(time_seconds, 0.01)

	var existing_idx: int = -1
	for i in range(_cached_scores.size()):
		if _cached_scores[i].get("name", "") == entry_name:
			existing_idx = i
			break

	var is_new_best: bool = false
	var entry: Dictionary = {}

	if existing_idx >= 0:
		var old_time: float = float(_cached_scores[existing_idx].get("time_seconds", 999.0))
		if rounded_time < old_time:
			is_new_best = true
			_cached_scores[existing_idx]["time_seconds"] = rounded_time
			_cached_scores[existing_idx]["status"] = status
			_cached_scores[existing_idx]["date"] = Time.get_date_string_from_system()
		entry = _cached_scores[existing_idx]
	else:
		is_new_best = true
		entry = {
			"name": entry_name,
			"time_seconds": rounded_time,
			"status": status,
			"date": Time.get_date_string_from_system()
		}
		_cached_scores.append(entry)

	_sort_scores()

	if _cached_scores.size() > 20:
		_cached_scores.resize(20)

	save_scores()
	scores_updated.emit()

	var rank: int = _cached_scores.find(entry) + 1

	# Submit to global online leaderboard if configured and it's a personal best
	if is_online_configured() and is_new_best:
		submit_score_online(entry["name"], rounded_time)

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
	_cached_scores.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var time_a: float = float(a.get("time_seconds", 999.0))
		var time_b: float = float(b.get("time_seconds", 999.0))
		return time_a < time_b
	)


# ── Online Leaderboard REST API (Dreamlo & Leaderboard Creator) ───────────────

func is_online_configured() -> bool:
	return online_enabled and not leaderboard_public_key.is_empty() and not leaderboard_secret_key.is_empty()


func configure_leaderboard_creator(public_code: String, secret_code: String) -> void:
	backend_type = BackendType.LEADERBOARD_CREATOR
	leaderboard_public_key = public_code.strip_edges()
	leaderboard_secret_key = secret_code.strip_edges()
	custom_api_base_url = "https://leaderboard.danq.me/api/v1"
	online_enabled = not leaderboard_public_key.is_empty() and not leaderboard_secret_key.is_empty()


func configure_dreamlo(public_code: String, private_code: String) -> void:
	backend_type = BackendType.DREAMLO
	leaderboard_public_key = public_code.strip_edges()
	leaderboard_secret_key = private_code.strip_edges()
	custom_api_base_url = "http://dreamlo.com/lb"
	online_enabled = not leaderboard_public_key.is_empty() and not leaderboard_secret_key.is_empty()


func configure_online(public_code: String, secret_code: String, base_url: String = "") -> void:
	if base_url.contains("dreamlo"):
		configure_dreamlo(public_code, secret_code)
	else:
		configure_leaderboard_creator(public_code, secret_code)
		if not base_url.is_empty():
			custom_api_base_url = base_url.strip_edges()


## Fetches global records asynchronously from the online REST service
func fetch_online_scores() -> void:
	if not is_online_configured():
		online_sync_completed.emit(false, false)
		return

	if _is_fetching_online:
		return
	_is_fetching_online = true

	var url: String = ""
	if backend_type == BackendType.DREAMLO:
		url = "%s/%s/json" % [custom_api_base_url, leaderboard_public_key]
	else:
		url = "%s/%s/top?limit=15" % [custom_api_base_url, leaderboard_public_key]

	var headers := ["User-Agent: VINADI-Godot-Client", "Accept: application/json"]
	var err := _fetch_http.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		_is_fetching_online = false
		online_sync_completed.emit(false, false)


func _on_fetch_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_is_fetching_online = false
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		online_sync_completed.emit(false, false)
		return

	var text := body.get_string_from_utf8()
	var parsed = JSON.parse_string(text)
	var new_scores: Array[Dictionary] = []

	if backend_type == BackendType.DREAMLO and parsed is Dictionary:
		# Dreamlo JSON format: {"dreamlo":{"leaderboard":{"entry":[...]}}}
		if parsed.has("dreamlo") and parsed["dreamlo"] is Dictionary:
			var lb = parsed["dreamlo"].get("leaderboard", {})
			if lb is Dictionary and lb.has("entry"):
				var raw_entries = lb["entry"]
				var entries: Array = []
				if raw_entries is Array:
					entries = raw_entries
				elif raw_entries is Dictionary:
					entries = [raw_entries]

				for item in entries:
					if item is Dictionary:
						var tag: String = clean_tag(str(item.get("name", "OPR")))
						var final_time: float = 0.0
						if item.has("text") and not str(item["text"]).strip_edges().is_empty():
							final_time = float(item["text"])
						elif item.has("score"):
							var s_val: float = float(item["score"])
							if s_val > 10000.0:
								final_time = maxf(0.01, 1000.0 - (s_val / 100.0))
							else:
								final_time = s_val / 100.0 if s_val > 100.0 else s_val
						new_scores.append({
							"name": tag,
							"time_seconds": snappedf(final_time, 0.01),
							"status": "DECONTAMINATED",
							"date": str(item.get("date", "DREAMLO"))
						})
	elif parsed is Array:
		# Leaderboard Creator format: [{"player_name":"...", "score":...}]
		for item in parsed:
			if item is Dictionary:
				var tag: String = clean_tag(str(item.get("player_name", item.get("name", "OPR"))))
				var p_time: float = float(item.get("score", item.get("time_seconds", 0.0)))
				new_scores.append({
					"name": tag,
					"time_seconds": snappedf(p_time, 0.01),
					"status": "DECONTAMINATED",
					"date": str(item.get("date", "ONLINE RECORD"))
				})

	if not new_scores.is_empty():
		_cached_scores = new_scores
		_sort_scores()
		save_scores()
		scores_updated.emit()
		online_sync_completed.emit(true, true)
		return

	online_sync_completed.emit(false, false)


## Submits run time (seconds) to the online REST service
func submit_score_online(p_name: String, time_seconds: float) -> void:
	if not is_online_configured():
		return

	var safe_name := p_name.strip_edges().left(20).uri_encode()
	var headers := ["User-Agent: VINADI-Godot-Client"]

	if backend_type == BackendType.DREAMLO:
		# Invert time into score so Dreamlo's duplicate replace algorithm automatically
		# keeps the FASTER time (higher score). Text field stores the exact readable seconds.
		var score_val: int = int(round(maxf(0.0, 1000.0 - time_seconds) * 100.0))
		var sec_int: int = int(round(time_seconds))
		var text_str := ("%.2f" % time_seconds).uri_encode()
		var url := "%s/%s/add/%s/%d/%d/%s" % [custom_api_base_url, leaderboard_secret_key, safe_name, score_val, sec_int, text_str]
		_submit_http.request(url, headers, HTTPClient.METHOD_GET)
	else:
		var url := "%s/%s/add/%s/%.2f" % [custom_api_base_url, leaderboard_secret_key, safe_name, time_seconds]
		_submit_http.request(url, headers, HTTPClient.METHOD_POST)


func _on_submit_request_completed(_result: int, _response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	# Refresh leaderboard after submission
	if is_online_configured():
		fetch_online_scores()
