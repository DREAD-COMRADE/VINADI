extends Logger
## Optional companion for perf_logger.gd (needs Godot 4.5+). Save as res://perf/perf_error_logger.gd
## Captures engine errors/warnings (thread-safe) so the report can show error spam.

const TYPES := ["ERROR", "WARNING", "SCRIPT", "SHADER"]
const MAX_UNIQUE := 100

var _mutex := Mutex.new()
var _start_us := Time.get_ticks_usec()
var _entries := {}
var _total := 0


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
	var t := (Time.get_ticks_usec() - _start_us) / 1000000.0
	var msg := rationale if rationale != "" else code
	var key := "%s:%d %s" % [file.get_file(), line, msg]
	_mutex.lock()
	_total += 1
	if _entries.has(key):
		_entries[key]["count"] += 1
		_entries[key]["last_t"] = t
	elif _entries.size() < MAX_UNIQUE:
		_entries[key] = {
			"count": 1, "type": TYPES[clampi(error_type, 0, TYPES.size() - 1)],
			"first_t": t, "last_t": t, "text": "%s (in %s)" % [key, function],
		}
	_mutex.unlock()


func snapshot() -> Dictionary:
	_mutex.lock()
	var out := {"total": _total, "entries": _entries.duplicate(true)}
	_mutex.unlock()
	return out
