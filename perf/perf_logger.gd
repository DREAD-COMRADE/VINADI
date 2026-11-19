extends Node
## PerfLogger - drop-in play-session profiler for Godot 4.x
##
## SETUP : save as res://perf/perf_logger.gd
##         Project Settings > Globals > Autoload > add it with name "PerfLogger" (put it at the TOP)
##         (optional) also save perf_error_logger.gd next to it -> captures engine errors/warnings (Godot 4.5+)
## HOTKEYS: F9  = "I just felt a freeze" marker
##          F10 = export report now (also auto-exports when the game quits)
## OUTPUT : user://perf_report_<time>.md   (Project > Open User Data Folder)
## OPTIONAL helpers you can call from your own code:
##   PerfLogger.mark("boss spawned")
##   PerfLogger.section_begin("spawn_enemies") ... PerfLogger.section_end("spawn_enemies")
##   var res = PerfLogger.timed_load("res://big.tscn")
##   var node = PerfLogger.timed_instantiate(packed_scene)

const HITCH_ABS_MS := 40.0       # any frame slower than this = hitch
const HITCH_REL_MULT := 2.5      # or slower than (rolling avg * this) and > 20 ms
const SAMPLE_INTERVAL := 1.0     # seconds between timeline samples
const MAX_HITCHES := 400
const MAX_FRAMES := 1000000
const MAX_SAMPLES := 7200
const SLOW_OP_MS := 4.0
const HOTKEY_MARK := KEY_F9
const HOTKEY_EXPORT := KEY_F10
const MB := 1048576.0

var _vp: Viewport
var _vp_rid: RID
var _start_us := 0
var _last_us := 0
var _frame := 0
var _frame_ms := PackedFloat32Array()
var _avg_ms := 16.7
var _hitches: Array = []
var _hitch_total := 0
var _samples: Array = []
var _marks: Array = []
var _slow_ops: Array = []
var _sections := {}
var _section_start := {}
var _scene_changes: Array = []
var _scene_path := ""
var _scene_changed_frame := 0
var _prev_snap := {}
var _added := {}
var _added_scenes: Array = []
var _added_frame := 0
var _added_total := 0
var _removed_total := 0
var _ops_frame: Array = []
var _sample_timer := 0.0
var _win_max := 0.0
var _win_sum := 0.0
var _win_n := 0
var _session := ""
var _err_logger = null
var _last_export_us := -10000000


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100000
	_session = Time.get_datetime_string_from_system().replace(":", "-")
	_start_us = Time.get_ticks_usec()
	_last_us = _start_us
	_vp = get_viewport()
	_vp_rid = _vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	get_tree().node_added.connect(_on_node_added)
	get_tree().node_removed.connect(_on_node_removed)
	_try_install_logger()
	_prev_snap = _snapshot()
	print("[PerfLogger] running. F9 = mark freeze, F10 = export report.")


func _try_install_logger() -> void:
	var v := Engine.get_version_info()
	if int(v["hex"]) < 0x040500:
		return
	var s = load("res://perf/perf_error_logger.gd")
	if s == null or not s.can_instantiate():
		return
	_err_logger = s.new()
	OS.add_logger(_err_logger)


func _t() -> float:
	return (Time.get_ticks_usec() - _start_us) / 1000000.0


func _on_node_added(n: Node) -> void:
	_added_total += 1
	_added_frame += 1
	var c := n.get_class()
	_added[c] = _added.get(c, 0) + 1
	if n.scene_file_path != "" and _added_scenes.size() < 8:
		_added_scenes.append(n.scene_file_path)


func _on_node_removed(_n: Node) -> void:
	_removed_total += 1


# ------------------------------------------------------------------ per frame
func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - _last_us) / 1000.0
	_last_us = now
	_frame += 1

	var cs := get_tree().current_scene
	var sp: String = cs.scene_file_path if cs else ""
	if sp != _scene_path:
		if _scene_changes.size() < 200:
			_scene_changes.append({"t": _t(), "frame": _frame, "from": _scene_path, "to": sp})
		_scene_path = sp
		_scene_changed_frame = _frame

	if _frame_ms.size() < MAX_FRAMES:
		_frame_ms.append(ms)

	if ms > HITCH_ABS_MS or (ms > 20.0 and ms > _avg_ms * HITCH_REL_MULT):
		_record_hitch(ms, delta)
	else:
		_avg_ms = lerpf(_avg_ms, ms, 0.05)

	_win_sum += ms
	_win_n += 1
	_win_max = maxf(_win_max, ms)
	_sample_timer += ms / 1000.0
	if _sample_timer >= SAMPLE_INTERVAL:
		_take_sample()

	_added.clear()
	_added_scenes.clear()
	_added_frame = 0
	_ops_frame.clear()


func _snapshot() -> Dictionary:
	var g := Performance.get_monitor
	return {
		"fps": g.call(Performance.TIME_FPS),
		"proc_ms": g.call(Performance.TIME_PROCESS) * 1000.0,
		"phys_ms": g.call(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		"nav_ms": g.call(Performance.TIME_NAVIGATION_PROCESS) * 1000.0,
		"render_cpu_ms": RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid),
		"render_gpu_ms": RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid),
		"draw_calls": g.call(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"objects_drawn": g.call(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		"prims": g.call(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"vram_mb": g.call(Performance.RENDER_VIDEO_MEM_USED) / MB,
		"tex_mb": g.call(Performance.RENDER_TEXTURE_MEM_USED) / MB,
		"buf_mb": g.call(Performance.RENDER_BUFFER_MEM_USED) / MB,
		"mem_mb": g.call(Performance.MEMORY_STATIC) / MB,
		"nodes": g.call(Performance.OBJECT_NODE_COUNT),
		"orphans": g.call(Performance.OBJECT_ORPHAN_NODE_COUNT),
		"objects": g.call(Performance.OBJECT_COUNT),
		"resources": g.call(Performance.OBJECT_RESOURCE_COUNT),
		"phys3d_active": g.call(Performance.PHYSICS_3D_ACTIVE_OBJECTS),
		"phys3d_pairs": g.call(Performance.PHYSICS_3D_COLLISION_PAIRS),
		"phys2d_active": g.call(Performance.PHYSICS_2D_ACTIVE_OBJECTS),
	}


func _record_hitch(ms: float, delta: float) -> void:
	_hitch_total += 1
	var s := _snapshot()
	var d := {}
	for k in ["nodes", "objects", "resources", "vram_mb", "mem_mb"]:
		d[k] = s[k] - _prev_snap.get(k, s[k])
	var h := {
		"t": _t(), "frame": _frame, "ms": ms, "delta_ms": delta * 1000.0,
		"outside_ms": ms - s["proc_ms"],
		"snap": s, "delta": d, "scene": _scene_path,
		"since_scene": _frame - _scene_changed_frame,
		"added_nodes": _added_frame, "added_classes": _added.duplicate(),
		"added_scenes": _added_scenes.duplicate(), "ops": _ops_frame.duplicate(),
	}
	if _hitches.size() < MAX_HITCHES:
		_hitches.append(h)
	else:
		var min_i := 0
		for i in _hitches.size():
			if _hitches[i]["ms"] < _hitches[min_i]["ms"]:
				min_i = i
		if ms > _hitches[min_i]["ms"]:
			_hitches[min_i] = h
	_prev_snap = s


func _take_sample() -> void:
	var s := _snapshot()
	s["t"] = _t()
	s["avg_ms"] = _win_sum / maxf(_win_n, 1)
	s["worst_ms"] = _win_max
	s["scene"] = _scene_path.get_file()
	_samples.append(s)
	if _samples.size() > MAX_SAMPLES:
		_samples.pop_front()
	_prev_snap = s
	_sample_timer = 0.0
	_win_sum = 0.0
	_win_n = 0
	_win_max = 0.0


# ------------------------------------------------------------------ public helpers
func mark(label: String) -> void:
	var acc := 0.0
	var worst := 0.0
	var i := _frame_ms.size() - 1
	while i >= 0 and acc < 4000.0:
		acc += _frame_ms[i]
		worst = maxf(worst, _frame_ms[i])
		i -= 1
	_marks.append({"t": _t(), "frame": _frame, "label": label, "scene": _scene_path,
		"worst_4s": worst, "snap": _snapshot()})
	print("[PerfLogger] mark: ", label, " (worst frame in last 4s: %.1f ms)" % worst)


func section_begin(label: String) -> void:
	_section_start[label] = Time.get_ticks_usec()


func section_end(label: String) -> void:
	if not _section_start.has(label):
		return
	var ms: float = (Time.get_ticks_usec() - int(_section_start[label])) / 1000.0
	_section_start.erase(label)
	var e: Dictionary = _sections.get(label, {"count": 0, "total": 0.0, "max": 0.0})
	e["count"] += 1
	e["total"] += ms
	e["max"] = maxf(e["max"], ms)
	_sections[label] = e
	_log_slow(label, ms)


func timed_load(path: String) -> Resource:
	var t := Time.get_ticks_usec()
	var r := load(path)
	_log_slow("load: " + path, (Time.get_ticks_usec() - t) / 1000.0)
	return r


func timed_instantiate(scene: PackedScene) -> Node:
	var t := Time.get_ticks_usec()
	var n := scene.instantiate()
	_log_slow("instantiate: " + scene.resource_path, (Time.get_ticks_usec() - t) / 1000.0)
	return n


func _log_slow(label: String, ms: float) -> void:
	if ms < SLOW_OP_MS:
		return
	_ops_frame.append("%s (%.1f ms)" % [label, ms])
	if _slow_ops.size() < 300:
		_slow_ops.append({"t": _t(), "frame": _frame, "label": label, "ms": ms})


# ------------------------------------------------------------------ input / exit
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == HOTKEY_MARK:
			mark("FREEZE FELT (F9)")
		elif event.keycode == HOTKEY_EXPORT:
			var p := export_report("manual (F10)")
			if p != "":
				OS.shell_show_in_file_manager(p)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		export_report("auto on window close")


func _exit_tree() -> void:
	export_report("auto on exit")
	if _err_logger != null:
		OS.remove_logger(_err_logger)
		_err_logger = null


# ------------------------------------------------------------------ report
func export_report(reason: String = "manual") -> String:
	if Time.get_ticks_usec() - _last_export_us < 1000000 and reason.begins_with("auto"):
		return ""
	_last_export_us = Time.get_ticks_usec()
	var md := _build_report(reason)
	var path := "user://perf_report_%s.md" % _session
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("[PerfLogger] could not write " + path)
		return ""
	f.store_string(md)
	f.close()
	var abs_path := ProjectSettings.globalize_path(path)
	print("[PerfLogger] report written: ", abs_path)
	return abs_path


func _s(x) -> String:
	return str(x).replace("|", "/").replace("\n", " ")


func _pct(a: PackedFloat32Array, p: float) -> float:
	return a[clampi(int(ceil(p / 100.0 * a.size())) - 1, 0, a.size() - 1)]


func _top(d: Dictionary, n: int) -> String:
	var keys := d.keys()
	keys.sort_custom(func(a, b): return d[a] > d[b])
	var parts: Array[String] = []
	for k in keys.slice(0, n):
		parts.append("%s x%d" % [k, d[k]])
	return ", ".join(PackedStringArray(parts))


func _hints(h: Dictionary) -> String:
	var s: Dictionary = h["snap"]
	var d: Dictionary = h["delta"]
	var ms: float = h["ms"]
	var out: Array[String] = []
	if s["render_gpu_ms"] > ms * 0.6:
		out.append("GPU-bound")
	if s["render_cpu_ms"] > ms * 0.6:
		out.append("render-CPU")
	if s["phys_ms"] > ms * 0.4:
		out.append("physics")
	if s["proc_ms"] < ms * 0.3:
		out.append("stall OUTSIDE main loop (vsync/driver/IO/thread wait/OS)")
	elif out.is_empty():
		out.append("heavy main-loop work (scripts/render submit)")
	if h["added_nodes"] >= 50:
		out.append("mass node spawn")
	if h["since_scene"] <= 10:
		out.append("right after scene change")
	if d["vram_mb"] >= 20.0:
		out.append("VRAM jump")
	if d["resources"] >= 50:
		out.append("many resources created")
	if not h["ops"].is_empty():
		out.append("slow op logged")
	return "; ".join(PackedStringArray(out))


func _sysinfo() -> Array[String]:
	var v := Engine.get_version_info()
	var rd := RenderingServer.get_rendering_device()
	var o: Array[String] = []
	o.append("- Godot: %s" % v["string"])
	o.append("- Build: %s | run from editor: %s" % ["debug" if OS.is_debug_build() else "release", OS.has_feature("editor")])
	o.append("- OS: %s %s | CPU: %s (%d threads)" % [OS.get_name(), OS.get_version(), OS.get_processor_name(), OS.get_processor_count()])
	o.append("- GPU: %s (%s) | API: %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(), RenderingServer.get_video_adapter_api_version()])
	o.append("- Renderer setting: %s | actual backend: %s" % [ProjectSettings.get_setting("rendering/renderer/rendering_method"), "RenderingDevice (Forward+/Mobile)" if rd != null else "OpenGL (Compatibility)"])
	o.append("- Window: %s | monitor refresh: %.0f Hz | vsync mode: %d (0 off, 1 on, 2 adaptive, 3 mailbox) | max_fps: %d" % [DisplayServer.window_get_size(), DisplayServer.screen_get_refresh_rate(), DisplayServer.window_get_vsync_mode(), Engine.max_fps])
	o.append("- Physics ticks/s: %d | time_scale: %.2f" % [Engine.physics_ticks_per_second, Engine.time_scale])
	if is_instance_valid(_vp):
		o.append("- 3D viewport: msaa %d | scaling mode %d | scale %.2f" % [_vp.msaa_3d, _vp.scaling_3d_mode, _vp.scaling_3d_scale])
	return o


func _build_report(reason: String) -> String:
	var L: Array[String] = []
	var dur := _t()
	L.append("# Godot Perf Report")
	L.append("")
	L.append("- Exported: %s (%s)" % [Time.get_datetime_string_from_system(), reason])
	L.append("- Session: %.1f s | frames: %d | hitches (>%.0f ms or >%.1fx avg): %d" % [dur, _frame, HITCH_ABS_MS, HITCH_REL_MULT, _hitch_total])
	L.append("")
	L.append("## Setup")
	L.append_array(_sysinfo())
	L.append("")

	# ---- frame time distribution
	var n := _frame_ms.size()
	if n > 0:
		var sorted := _frame_ms.duplicate()
		sorted.sort()
		L.append("## Frame time distribution")
		L.append("- avg FPS: %.1f | p50 %.1f ms | p95 %.1f ms | p99 %.1f ms | p99.9 %.1f ms | max %.1f ms" % [
			_frame / maxf(dur, 0.001), _pct(sorted, 50), _pct(sorted, 95), _pct(sorted, 99), _pct(sorted, 99.9), sorted[n - 1]])
		var limits := [33.4, 50.0, 100.0, 250.0, 500.0, 1000.0]
		var counts := [0, 0, 0, 0, 0, 0]
		for ft in _frame_ms:
			for i in limits.size():
				if ft > limits[i]:
					counts[i] += 1
		var parts: Array[String] = []
		for i in limits.size():
			parts.append(">%.0f ms: %d" % [limits[i], counts[i]])
		L.append("- frames slower than: " + " | ".join(PackedStringArray(parts)))
		L.append("")

	# ---- hitches
	var hs: Array = _hitches.duplicate()
	hs.sort_custom(func(a, b): return a["t"] < b["t"])
	L.append("## Hitches (chronological, %d kept of %d)" % [hs.size(), _hitch_total])
	L.append("`outside` = frame ms minus main-loop ms. `proc` includes script + render submission. rCPU/rGPU = measured viewport render time (0 = not supported by this renderer).")
	L.append("")
	L.append("| # | t(s) | ms | scene | frames since scene chg | proc | phys | rCPU | rGPU | outside | draws | +nodes | hints |")
	L.append("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
	var idx := 0
	for h in hs:
		idx += 1
		var s: Dictionary = h["snap"]
		L.append("| %d | %.1f | %.1f | %s | %d | %.1f | %.1f | %.1f | %.1f | %.1f | %d | %d | %s |" % [
			idx, h["t"], h["ms"], _s(h["scene"].get_file()), h["since_scene"], s["proc_ms"], s["phys_ms"],
			s["render_cpu_ms"], s["render_gpu_ms"], h["outside_ms"], s["draw_calls"], h["added_nodes"], _s(_hints(h))])
	L.append("")

	# ---- clustering
	if hs.size() > 0:
		var near := 0
		var mid := 0
		var late := 0
		for h in hs:
			if h["since_scene"] <= 30:
				near += 1
			elif h["since_scene"] <= 300:
				mid += 1
			else:
				late += 1
		L.append("## Hitch clustering")
		L.append("- within 30 frames of a scene change: %d | 31-300 frames after: %d | later: %d" % [near, mid, late])
		if hs.size() >= 3:
			var iv: Array = []
			for i in range(1, hs.size()):
				iv.append(hs[i]["t"] - hs[i - 1]["t"])
			var siv := iv.duplicate()
			siv.sort()
			var shown: Array[String] = []
			for x in iv.slice(0, 25):
				shown.append("%.1f" % x)
			L.append("- gaps between hitches (s): median %.1f, min %.1f, max %.1f" % [siv[siv.size() / 2], siv[0], siv[-1]])
			L.append("- first gaps: " + ", ".join(PackedStringArray(shown)) + "  (similar numbers = periodic cause, e.g. timer/autosave/GC-like spawn)")
		L.append("")

	# ---- worst hitches detail
	var worst: Array = _hitches.duplicate()
	worst.sort_custom(func(a, b): return a["ms"] > b["ms"])
	L.append("## Worst hitches - detail")
	for i in mini(15, worst.size()):
		var h: Dictionary = worst[i]
		var s: Dictionary = h["snap"]
		var d: Dictionary = h["delta"]
		L.append("")
		L.append("### %d. %.1f ms at t=%.1fs (frame %d)" % [i + 1, h["ms"], h["t"], h["frame"]])
		L.append("- scene: %s (%d frames after scene change)" % [h["scene"], h["since_scene"]])
		L.append("- main loop: proc %.1f | phys %.1f | nav %.1f | render cpu %.1f gpu %.1f | outside main loop ~%.1f ms" % [s["proc_ms"], s["phys_ms"], s["nav_ms"], s["render_cpu_ms"], s["render_gpu_ms"], h["outside_ms"]])
		L.append("- render: draws %d | objects %d | primitives %d | vram %.0f MB (tex %.0f, buf %.0f)" % [s["draw_calls"], s["objects_drawn"], s["prims"], s["vram_mb"], s["tex_mb"], s["buf_mb"]])
		L.append("- physics: 3D active %d, pairs %d | 2D active %d" % [s["phys3d_active"], s["phys3d_pairs"], s["phys2d_active"]])
		L.append("- delta vs previous sample: nodes %+d, objects %+d, resources %+d, vram %+.1f MB, mem %+.1f MB" % [d["nodes"], d["objects"], d["resources"], d["vram_mb"], d["mem_mb"]])
		L.append("- totals: nodes %d | orphans %d | resources %d | mem %.0f MB" % [s["nodes"], s["orphans"], s["resources"], s["mem_mb"]])
		if h["added_nodes"] > 0:
			L.append("- nodes added during this frame: %d (%s)" % [h["added_nodes"], _top(h["added_classes"], 6)])
		if not h["added_scenes"].is_empty():
			L.append("- scenes instanced: " + ", ".join(PackedStringArray(h["added_scenes"])))
		if not h["ops"].is_empty():
			L.append("- slow ops: " + "; ".join(PackedStringArray(h["ops"])))
		L.append("- hints: " + _hints(h))
	L.append("")

	# ---- marks
	L.append("## F9 / manual marks (felt freezes)")
	if _marks.is_empty():
		L.append("- none")
	else:
		L.append("| t(s) | label | scene | worst frame in prior 4s | fps | nodes | draws | vram MB |")
		L.append("|---|---|---|---|---|---|---|---|")
		for m in _marks:
			var s: Dictionary = m["snap"]
			L.append("| %.1f | %s | %s | %.1f ms | %.0f | %d | %d | %.0f |" % [m["t"], _s(m["label"]), _s(m["scene"].get_file()), m["worst_4s"], s["fps"], s["nodes"], s["draw_calls"], s["vram_mb"]])
	L.append("")

	# ---- scene changes
	L.append("## Scene changes")
	if _scene_changes.is_empty():
		L.append("- none")
	for sc in _scene_changes:
		L.append("- t=%.1fs frame %d: %s -> %s" % [sc["t"], sc["frame"], sc["from"].get_file(), sc["to"].get_file()])
	L.append("")

	# ---- slow ops and sections
	L.append("## Slow operations (>= %.0f ms)" % SLOW_OP_MS)
	if _slow_ops.is_empty():
		L.append("- none logged (only timed_load / timed_instantiate / section_begin-end are tracked)")
	else:
		var ops: Array = _slow_ops.duplicate()
		ops.sort_custom(func(a, b): return a["ms"] > b["ms"])
		for o in ops.slice(0, 40):
			L.append("- %.1f ms | t=%.1fs | frame %d | %s" % [o["ms"], o["t"], o["frame"], o["label"]])
	if not _sections.is_empty():
		L.append("")
		L.append("### Timed sections")
		L.append("| section | calls | avg ms | max ms | total ms |")
		L.append("|---|---|---|---|---|")
		for k in _sections:
			var e: Dictionary = _sections[k]
			L.append("| %s | %d | %.2f | %.2f | %.1f |" % [_s(k), e["count"], e["total"] / maxf(e["count"], 1), e["max"], e["total"]])
	L.append("")

	# ---- engine errors
	if _err_logger != null:
		var snap: Dictionary = _err_logger.snapshot()
		L.append("## Engine errors/warnings (total %d, %d unique)" % [snap["total"], snap["entries"].size()])
		L.append("Error spam every frame can itself cause stutter.")
		var ents: Array = snap["entries"].values()
		ents.sort_custom(func(a, b): return a["count"] > b["count"])
		for e in ents.slice(0, 30):
			L.append("- x%d [%s] first t=%.1fs last t=%.1fs: %s" % [e["count"], e["type"], e["first_t"], e["last_t"], e["text"]])
		L.append("")

	# ---- leak trend
	if _samples.size() >= 2:
		var a: Dictionary = _samples[0]
		var b: Dictionary = _samples[_samples.size() - 1]
		L.append("## Growth over session (first vs last sample)")
		L.append("| metric | first | last | change |")
		L.append("|---|---|---|---|")
		for k in ["nodes", "orphans", "resources", "objects", "mem_mb", "vram_mb"]:
			L.append("| %s | %.1f | %.1f | %+.1f |" % [k, a[k], b[k], b[k] - a[k]])
		L.append("- nodes added total: %d | nodes removed total: %d" % [_added_total, _removed_total])
		L.append("")

	# ---- timeline
	L.append("## Timeline (%.0f s samples)" % SAMPLE_INTERVAL)
	L.append("| t(s) | scene | fps | worst ms | nodes | orphans | resources | mem MB | vram MB | draws | phys3d active |")
	L.append("|---|---|---|---|---|---|---|---|---|---|---|")
	var stride := maxi(1, int(ceil(_samples.size() / 240.0)))
	var i := 0
	while i < _samples.size():
		var s: Dictionary = _samples[i]
		L.append("| %.0f | %s | %.0f | %.1f | %d | %d | %d | %.0f | %.0f | %d | %d |" % [
			s["t"], _s(s["scene"]), 1000.0 / maxf(s["avg_ms"], 0.001), s["worst_ms"], s["nodes"], s["orphans"],
			s["resources"], s["mem_mb"], s["vram_mb"], s["draw_calls"], s["phys3d_active"]])
		i += stride
	if stride > 1:
		L.append("(showing every %dth sample)" % stride)
	return "\n".join(PackedStringArray(L))
