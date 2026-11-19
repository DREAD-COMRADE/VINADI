extends Node
## PerfLogger PRO - play-session profiler for Godot 4.5+ (Windows gets full OS counters)
##
## SETUP : overwrite res://perf/perf_logger.gd with this file (Autoload "PerfLogger", top of list).
##         Keep perf_error_logger.gd next to it (optional, captures engine errors/warnings).
## HOTKEYS: F9 = "I felt a freeze" marker | F10 = export report now | auto-exports on quit.
## OUTPUT : user://perf_report_<time>.md  (Project > Open User Data Folder)
##
## WHAT MAKES THIS DIFFERENT FROM v1
##  1. FRAME PHASES: every frame is split into frame-start / process / after-process(deferred) / render.
##     A stall is attributed to the phase the main thread was stuck in.
##  2. WATCHDOG THREAD: keeps running while the main thread is frozen. Detects stalls live (>250 ms),
##     records the phase + open sections (timed_load / section_begin) at that moment.
##  3. OS COUNTERS (Windows, background thread via typeperf): process CPU, system CPU, GPU 3D/copy/compute
##     usage of THIS game vs other apps, GPU memory, disk reads, page faults, free RAM, DPC time.
##     They keep sampling during a freeze, so the report shows "was the CPU/GPU/disk busy during the freeze?"
##  4. AUTO-DIAGNOSIS: rule-based hints per stall/hitch (heuristics, check them against the raw numbers).
##
## OPTIONAL HELPERS
##   PerfLogger.mark("text")                      PerfLogger.section_begin("x") / section_end("x")
##   PerfLogger.timed_load(path)                  PerfLogger.timed_instantiate(packed_scene)

const HITCH_ABS_MS := 40.0
const HITCH_REL_MULT := 2.5
const STALL_MS := 250.0
const SAMPLE_INTERVAL := 1.0
const MAX_HITCHES := 400
const MAX_STALLS := 100
const MAX_FRAMES := 1000000
const MAX_SAMPLES := 7200
const SLOW_OP_MS := 4.0
const HOTKEY_MARK := KEY_F9
const HOTKEY_EXPORT := KEY_F10
const USE_OS_COUNTERS := true
const MB := 1048576.0

enum Phase { BOOT, PRE, PROCESS, DEFERRED, RENDER, PHYSICS }
const PHASE_NAMES := [
	"boot",
	"frame-start (OS events, input, physics step, timers)",
	"process (user _process code)",
	"after-process (deferred calls, scene change, queue_free, RS sync)",
	"render (draw + swap + GPU driver)",
	"physics (user _physics_process code)",
]
const PH_MAP := [Phase.PROCESS, Phase.DEFERRED, Phase.RENDER, Phase.PRE]
const PH_SHORT := ["process", "deferred", "render", "frame-start"]
const OS_KEYS := ["cpu_total", "dpc", "interrupt", "freq_mhz", "avail_mb", "pages_sec", "disk_read_mbs",
	"disk_lat_ms", "p_cpu", "p_io_mbs", "p_faults", "p_threads", "p_ws_mb", "gpu_3d", "gpu_copy",
	"gpu_compute", "gpu_other_3d", "gpu_mem_mb", "gpu_adapter_mb"]


class Tail extends Node:
	var pl
	func _process(_d: float) -> void:
		pl._on_tail_process()
	func _physics_process(_d: float) -> void:
		pl._on_tail_physics()


# ---- shared state (guarded by _mx where threads touch it)
var _mx := Mutex.new()
var _phase := 0
var _phase_us := 0
var _ts := PackedInt64Array()
var _wd_scene := ""
var _open_secs := {}
var _stalls: Array = []
var _os_latest := {}
var _os_rows: Array = []
var _os_status := "not started"
var _os_cols := 0
var _os_gpu_cols := 0
var _os_proc_cols := 0
var _os_rows_total := 0
var _os_found_rows := 0

# ---- main-thread state
var _vp: Viewport
var _vp_rid: RID
var _start_us := 0
var _last_us := 0
var _frame := 0
var _frame_ms := PackedFloat32Array()
var _pa_proc := PackedFloat32Array()
var _pa_def := PackedFloat32Array()
var _pa_rend := PackedFloat32Array()
var _pa_pre := PackedFloat32Array()
var _avg_ms := 16.7
var _hitches: Array = []
var _hitch_total := 0
var _samples: Array = []
var _marks: Array = []
var _slow_ops: Array = []
var _sections := {}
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
var _power_plan := "?"

# ---- threads
var _wd_thread: Thread
var _wd_quit := false
var _os_thread: Thread
var _os_quit := false
var _tp_pid := -1
var _tp_pipe: FileAccess


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100000
	process_physics_priority = -100000
	_ts.resize(6)
	_session = Time.get_datetime_string_from_system().replace(":", "-")
	_start_us = Time.get_ticks_usec()
	_last_us = _start_us
	_phase_us = _start_us
	_vp = get_viewport()
	_vp_rid = _vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	var tail := Tail.new()
	tail.pl = self
	tail.process_mode = Node.PROCESS_MODE_ALWAYS
	tail.process_priority = 100000
	tail.process_physics_priority = 100000
	add_child(tail)
	get_tree().node_added.connect(_on_node_added)
	get_tree().node_removed.connect(_on_node_removed)
	RenderingServer.frame_pre_draw.connect(_on_pre_draw)
	RenderingServer.frame_post_draw.connect(_on_post_draw)
	_try_install_logger()
	_probe_system()
	_start_os_sampler()
	_set_phase(Phase.PRE)
	_prev_snap = _snapshot()
	_wd_thread = Thread.new()
	_wd_thread.start(_wd_loop)
	print("[PerfLogger PRO] running. F9 = mark freeze, F10 = export report.")


func _try_install_logger() -> void:
	var v := Engine.get_version_info()
	if int(v["hex"]) < 0x040500:
		return
	var s = load("res://perf/perf_error_logger.gd")
	if s == null or not s.can_instantiate():
		return
	_err_logger = s.new()
	OS.add_logger(_err_logger)


func _probe_system() -> void:
	if OS.get_name() == "Windows":
		var out := []
		OS.execute("powercfg", ["/getactivescheme"], out, true)
		if out.size() > 0:
			_power_plan = str(out[0]).strip_edges()


func _t() -> float:
	return (Time.get_ticks_usec() - _start_us) / 1000000.0


# ------------------------------------------------------------------ phase tracking
func _set_phase(p: int, stamp: bool = true) -> void:
	var now := Time.get_ticks_usec()
	_mx.lock()
	_phase = p
	_phase_us = now
	if stamp:
		_ts[p] = now
	_mx.unlock()


func _on_pre_draw() -> void:
	_set_phase(Phase.RENDER)


func _on_post_draw() -> void:
	_set_phase(Phase.PRE)


func _on_tail_process() -> void:
	_set_phase(Phase.DEFERRED)


func _on_tail_physics() -> void:
	_set_phase(Phase.PRE, false)


func _physics_process(_delta: float) -> void:
	_set_phase(Phase.PHYSICS, false)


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
	_mx.lock()
	var t_def: int = _ts[Phase.DEFERRED]
	var t_rend: int = _ts[Phase.RENDER]
	var t_pre: int = _ts[Phase.PRE]
	_phase = Phase.PROCESS
	_phase_us = now
	_ts[Phase.PROCESS] = now
	_wd_scene = _scene_path
	_mx.unlock()

	var ms := (now - _last_us) / 1000.0
	var ph_proc := maxf((t_def - _last_us) / 1000.0, 0.0)
	var ph_def := maxf((t_rend - t_def) / 1000.0, 0.0)
	var ph_rend := maxf((t_pre - t_rend) / 1000.0, 0.0)
	var ph_pre := maxf((now - t_pre) / 1000.0, 0.0)
	if t_def == 0:
		ph_proc = ms
		ph_def = 0.0
		ph_rend = 0.0
		ph_pre = 0.0
	elif t_rend < t_def or t_pre < t_rend:
		ph_def = maxf((now - t_def) / 1000.0, 0.0)
		ph_rend = 0.0
		ph_pre = 0.0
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
		_pa_proc.append(ph_proc)
		_pa_def.append(ph_def)
		_pa_rend.append(ph_rend)
		_pa_pre.append(ph_pre)

	if ms > HITCH_ABS_MS or (ms > 20.0 and ms > _avg_ms * HITCH_REL_MULT):
		_record_hitch(ms, delta, [ph_proc, ph_def, ph_rend, ph_pre])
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
	}


func _record_hitch(ms: float, delta: float, phs: Array) -> void:
	_hitch_total += 1
	var s := _snapshot()
	var d := {}
	for k in ["nodes", "objects", "resources", "vram_mb", "mem_mb"]:
		d[k] = s[k] - _prev_snap.get(k, s[k])
	var dom := 0
	for i in range(1, 4):
		if phs[i] > phs[dom]:
			dom = i
	var t := _t()
	var h := {
		"t": t, "t0": t - ms / 1000.0, "frame": _frame, "ms": ms, "delta_ms": delta * 1000.0,
		"ph": phs, "dom": dom, "snap": s, "delta": d, "scene": _scene_path,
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
	_mx.lock()
	var osl := _os_latest.duplicate()
	_mx.unlock()
	_marks.append({"t": _t(), "frame": _frame, "label": label, "scene": _scene_path,
		"worst_4s": worst, "snap": _snapshot(), "os": osl})
	print("[PerfLogger] mark: ", label, " (worst frame in last 4s: %.1f ms)" % worst)


func section_begin(label: String) -> void:
	_mx.lock()
	_open_secs[label] = Time.get_ticks_usec()
	_mx.unlock()


func section_end(label: String) -> void:
	_mx.lock()
	var st: int = _open_secs.get(label, -1)
	_open_secs.erase(label)
	_mx.unlock()
	if st < 0:
		return
	var ms := (Time.get_ticks_usec() - st) / 1000.0
	var e: Dictionary = _sections.get(label, {"count": 0, "total": 0.0, "max": 0.0})
	e["count"] += 1
	e["total"] += ms
	e["max"] = maxf(e["max"], ms)
	_sections[label] = e
	_log_slow(label, ms)


func timed_load(path: String) -> Resource:
	var lbl := "load: " + path
	section_begin(lbl)
	var r := load(path)
	section_end(lbl)
	return r


func timed_instantiate(scene: PackedScene) -> Node:
	var lbl := "instantiate: " + scene.resource_path
	section_begin(lbl)
	var n := scene.instantiate()
	section_end(lbl)
	return n


func _log_slow(label: String, ms: float) -> void:
	if ms < SLOW_OP_MS:
		return
	_ops_frame.append("%s (%.1f ms)" % [label, ms])
	if _slow_ops.size() < 300:
		_slow_ops.append({"t": _t(), "frame": _frame, "label": label, "ms": ms})


# ------------------------------------------------------------------ watchdog thread
func _wd_loop() -> void:
	var cur := {}
	while not _wd_quit:
		OS.delay_msec(25)
		var now := Time.get_ticks_usec()
		_mx.lock()
		var ph := _phase
		var ph_us := _phase_us
		var sc := _wd_scene
		var opens: Array = _open_secs.keys()
		_mx.unlock()
		var since := (now - ph_us) / 1000.0
		if not cur.is_empty() and ph_us != cur["p0_us"]:
			cur["dur_ms"] = (ph_us - cur["p0_us"]) / 1000.0
			cur["start_t"] = (cur["p0_us"] - _start_us) / 1000000.0
			cur["end_t"] = (ph_us - _start_us) / 1000000.0
			_mx.lock()
			if _stalls.size() < MAX_STALLS:
				_stalls.append(cur)
			_mx.unlock()
			cur = {}
		if cur.is_empty():
			if since >= STALL_MS:
				cur = {"p0_us": ph_us, "phase": ph, "scene": sc, "open": opens}
		else:
			for o in opens:
				if not cur["open"].has(o):
					cur["open"].append(o)


# ------------------------------------------------------------------ OS counter sampler (Windows)
func _start_os_sampler() -> void:
	if not USE_OS_COUNTERS:
		_os_status = "disabled in script"
		return
	if OS.get_name() != "Windows":
		_os_status = "unavailable (only implemented for Windows)"
		return
	var exe := OS.get_executable_path().get_file().get_basename()
	var args: PackedStringArray = [
		"\\Processor Information(_Total)\\% Processor Time",
		"\\Processor Information(_Total)\\% DPC Time",
		"\\Processor Information(_Total)\\% Interrupt Time",
		"\\Processor Information(_Total)\\Processor Frequency",
		"\\Memory\\Available MBytes",
		"\\Memory\\Pages/sec",
		"\\PhysicalDisk(_Total)\\Disk Read Bytes/sec",
		"\\PhysicalDisk(_Total)\\Avg. Disk sec/Read",
		"\\Process(%s*)\\ID Process" % exe,
		"\\Process(%s*)\\%% Processor Time" % exe,
		"\\Process(%s*)\\IO Read Bytes/sec" % exe,
		"\\Process(%s*)\\Page Faults/sec" % exe,
		"\\Process(%s*)\\Thread Count" % exe,
		"\\Process(%s*)\\Working Set - Private" % exe,
		"\\GPU Engine(*)\\Utilization Percentage",
		"\\GPU Process Memory(*)\\Dedicated Usage",
		"\\GPU Adapter Memory(*)\\Dedicated Usage",
		"-si", "1",
	]
	var r := OS.execute_with_pipe("typeperf", args)
	if r.is_empty():
		_os_status = "failed to start typeperf"
		return
	_tp_pipe = r["stdio"]
	_tp_pid = r["pid"]
	_os_status = "running (typeperf pid %d)" % _tp_pid
	_os_thread = Thread.new()
	_os_thread.start(_os_loop.bind(OS.get_process_id()))


func _os_loop(my_pid: int) -> void:
	var cols: Array = []
	var empties := 0
	while not _os_quit:
		var line := _tp_pipe.get_line().strip_edges()
		if line == "":
			empties += 1
			if empties > 100:
				break
			OS.delay_msec(50)
			continue
		empties = 0
		if not line.begins_with("\""):
			continue
		var cells := _csv(line)
		if cols.is_empty():
			cols = _os_prepare(cells)
			continue
		var row := _os_parse(cols, cells, my_pid)
		_mx.lock()
		_os_latest = row
		_os_rows.append(row)
		if _os_rows.size() > MAX_SAMPLES:
			_os_rows.pop_front()
		_os_rows_total += 1
		if row.get("found", false):
			_os_found_rows += 1
		_mx.unlock()
	_mx.lock()
	if _os_rows_total == 0:
		_os_status = "typeperf produced no data (counter names may be localized / counters unavailable)"
	elif _os_status.begins_with("running"):
		_os_status = "stopped"
	_mx.unlock()


func _csv(line: String) -> PackedStringArray:
	return line.trim_prefix("\"").trim_suffix("\"").split("\",\"")


func _cpath(cell: String) -> Array:
	var s := cell
	if s.begins_with("\\\\"):
		var k := s.find("\\", 2)
		if k >= 0:
			s = s.substr(k)
	var rest := s.trim_prefix("\\")
	var bs := rest.find("\\")
	if bs < 0:
		return ["", "", ""]
	var obj_part := rest.substr(0, bs)
	var counter := rest.substr(bs + 1)
	var obj := obj_part
	var inst := ""
	var lp := obj_part.find("(")
	if lp >= 0:
		obj = obj_part.substr(0, lp)
		inst = obj_part.substr(lp + 1, obj_part.length() - lp - 2)
	return [obj, inst, counter]


func _kind(obj: String, counter: String) -> String:
	match obj:
		"Processor Information":
			match counter:
				"% Processor Time":
					return "cpu_total"
				"% DPC Time":
					return "dpc"
				"% Interrupt Time":
					return "interrupt"
				"Processor Frequency":
					return "freq"
		"Memory":
			match counter:
				"Available MBytes":
					return "avail"
				"Pages/sec":
					return "pages"
		"PhysicalDisk":
			match counter:
				"Disk Read Bytes/sec":
					return "disk_read"
				"Avg. Disk sec/Read":
					return "disk_lat"
		"Process":
			match counter:
				"ID Process":
					return "p_pid"
				"% Processor Time":
					return "p_cpu"
				"IO Read Bytes/sec":
					return "p_io"
				"Page Faults/sec":
					return "p_faults"
				"Thread Count":
					return "p_threads"
				"Working Set - Private":
					return "p_ws"
		"GPU Engine":
			if counter == "Utilization Percentage":
				return "g_eng"
		"GPU Process Memory":
			if counter == "Dedicated Usage":
				return "g_pmem"
		"GPU Adapter Memory":
			if counter == "Dedicated Usage":
				return "g_amem"
	return ""


func _os_prepare(header: PackedStringArray) -> Array:
	var cols: Array = []
	var gpu_cols := 0
	var proc_cols := 0
	for i in header.size():
		var p := _cpath(header[i])
		var inst: String = p[1]
		var c := {"k": "", "inst": inst, "pid": -1, "eng": ""}
		if i > 0:
			c["k"] = _kind(p[0], p[2])
			if c["k"] == "g_eng" or c["k"] == "g_pmem":
				gpu_cols += 1
				if inst.begins_with("pid_"):
					var parts := inst.split("_")
					if parts.size() > 1:
						c["pid"] = parts[1].to_int()
				var e := inst.rfind("engtype_")
				if e >= 0:
					c["eng"] = inst.substr(e + 8)
			elif c["k"] == "p_pid":
				proc_cols += 1
		cols.append(c)
	_mx.lock()
	_os_cols = header.size() - 1
	_os_gpu_cols = gpu_cols
	_os_proc_cols = proc_cols
	_mx.unlock()
	return cols


func _os_parse(cols: Array, cells: PackedStringArray, my_pid: int) -> Dictionary:
	var row := {"t": _t(), "found": false}
	for k in OS_KEYS:
		row[k] = 0.0
	var procs := {}
	var g3d := 0.0
	var gcopy := 0.0
	var gcomp := 0.0
	var goth := 0.0
	var gmem := 0.0
	var amem := 0.0
	var n := mini(cols.size(), cells.size())
	for i in range(1, n):
		var c: Dictionary = cols[i]
		var k: String = c["k"]
		if k == "":
			continue
		var v := cells[i].to_float()
		match k:
			"cpu_total":
				row["cpu_total"] = v
			"dpc":
				row["dpc"] = v
			"interrupt":
				row["interrupt"] = v
			"freq":
				row["freq_mhz"] = v
			"avail":
				row["avail_mb"] = v
			"pages":
				row["pages_sec"] = v
			"disk_read":
				row["disk_read_mbs"] = v / MB
			"disk_lat":
				row["disk_lat_ms"] = v * 1000.0
			"p_pid", "p_cpu", "p_io", "p_faults", "p_threads", "p_ws":
				var inst: String = c["inst"]
				var d: Dictionary = procs.get(inst, {})
				d[k] = v
				procs[inst] = d
			"g_eng":
				if c["pid"] == my_pid:
					var e: String = c["eng"]
					if e == "3D":
						g3d += v
					elif e == "Copy":
						gcopy += v
					elif e.begins_with("Compute"):
						gcomp += v
				elif c["eng"] == "3D":
					goth += v
			"g_pmem":
				if c["pid"] == my_pid:
					gmem += v
			"g_amem":
				amem = maxf(amem, v)
	for inst in procs:
		var pd: Dictionary = procs[inst]
		if int(pd.get("p_pid", -1)) == my_pid:
			row["found"] = true
			row["p_cpu"] = pd.get("p_cpu", 0.0)
			row["p_io_mbs"] = pd.get("p_io", 0.0) / MB
			row["p_faults"] = pd.get("p_faults", 0.0)
			row["p_threads"] = pd.get("p_threads", 0.0)
			row["p_ws_mb"] = pd.get("p_ws", 0.0) / MB
			break
	row["gpu_3d"] = g3d
	row["gpu_copy"] = gcopy
	row["gpu_compute"] = gcomp
	row["gpu_other_3d"] = goth
	row["gpu_mem_mb"] = gmem / MB
	row["gpu_adapter_mb"] = amem / MB
	return row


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
	_wd_quit = true
	_os_quit = true
	if _tp_pid > 0:
		OS.kill(_tp_pid)
	if _wd_thread != null and _wd_thread.is_started():
		_wd_thread.wait_to_finish()
	if _os_thread != null and _os_thread.is_started():
		for i in 20:
			if not _os_thread.is_alive():
				break
			OS.delay_msec(25)
		if not _os_thread.is_alive():
			_os_thread.wait_to_finish()
	if _err_logger != null:
		OS.remove_logger(_err_logger)
		_err_logger = null


# ------------------------------------------------------------------ report helpers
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


func _os_window(t0: float, t1: float) -> Dictionary:
	var n := 0
	var sums := {}
	var maxs := {}
	_mx.lock()
	for r in _os_rows:
		if r["t"] > t0 and r["t"] - 1.0 < t1:
			n += 1
			for k in OS_KEYS:
				var v: float = r.get(k, 0.0)
				sums[k] = sums.get(k, 0.0) + v
				maxs[k] = maxf(maxs.get(k, -1e30), v)
	_mx.unlock()
	var avg := {}
	for k in OS_KEYS:
		avg[k] = sums.get(k, 0.0) / maxf(n, 1)
		if not maxs.has(k):
			maxs[k] = 0.0
	return {"n": n, "avg": avg, "max": maxs}


func _osl(w: Dictionary) -> String:
	if w.is_empty() or w["n"] == 0:
		return "no OS counter samples overlap this event"
	var a: Dictionary = w["avg"]
	var m: Dictionary = w["max"]
	return "process CPU %.0f%% avg / %.0f%% max (100 = one core) | system CPU %.0f%% | GPU 3D (this game) %.0f%% avg / %.0f%% max | GPU 3D other apps %.0f%% | process disk read %.1f MB/s | RAM free %.0f MB | page faults %.0f/s | DPC %.1f%%" % [
		a["p_cpu"], m["p_cpu"], a["cpu_total"], a["gpu_3d"], m["gpu_3d"], a["gpu_other_3d"],
		a["p_io_mbs"], a["avail_mb"], a["p_faults"], a["dpc"]]


func _diagnose(ph: int, w: Dictionary, opens: Array) -> Array[String]:
	var out: Array[String] = []
	var a: Dictionary = w.get("avg", {})
	var have: bool = (not a.is_empty()) and int(w.get("n", 0)) > 0
	var cpu: float = a.get("p_cpu", 0.0)
	var g3d: float = a.get("gpu_3d", 0.0)
	var io: float = a.get("p_io_mbs", 0.0)
	match ph:
		Phase.RENDER:
			out.append("main thread stuck in RENDER (draw / swap / GPU driver)")
			if have:
				if g3d >= 80.0:
					out.append("GPU 3D engine busy -> GPU-bound or a huge GPU workload")
				elif cpu >= 150.0:
					out.append("several CPU threads busy while GPU idle -> driver compiling shaders/programs in parallel")
				elif cpu >= 70.0:
					out.append("one CPU thread pegged while GPU idle -> CPU-side GL work on the main thread (shader compile/link, texture or mesh upload)")
				elif io >= 20.0:
					out.append("disk reads during render -> lazy resource streaming")
				else:
					out.append("CPU and GPU both idle -> blocked on a lock/fence/driver sync/vsync, or GPU shared with another app")
		Phase.PROCESS:
			out.append("main thread stuck in PROCESS (user _process code)")
			if not opens.is_empty():
				out.append("open timed sections: " + ", ".join(PackedStringArray(opens)))
			else:
				out.append("no open section -> wrap suspects with section_begin/end or timed_load to find the line")
			if have and io >= 20.0:
				out.append("process was reading disk -> synchronous load() in script")
		Phase.DEFERRED:
			out.append("main thread stuck in AFTER-PROCESS (call_deferred, change_scene, instantiate/add_child via deferred, queue_free of big trees)")
			if not opens.is_empty():
				out.append("open timed sections: " + ", ".join(PackedStringArray(opens)))
			if have and io >= 20.0:
				out.append("disk reads during this phase -> scene/resource loading")
		Phase.PRE:
			out.append("main thread stuck in FRAME-START (OS events, input, physics step, timers)")
			out.append("check: window being dragged/resized, heavy physics step, blocking OS call")
		Phase.PHYSICS:
			out.append("main thread stuck in user _physics_process code")
			if not opens.is_empty():
				out.append("open timed sections: " + ", ".join(PackedStringArray(opens)))
		_:
			out.append("main thread stuck during boot")
	if have:
		var avail: float = a.get("avail_mb", 0.0)
		if avail > 0.0 and avail < 1500.0:
			out.append("low free RAM (%.0f MB) -> memory pressure" % avail)
		if a.get("pages_sec", 0.0) >= 500.0:
			out.append("high paging (%.0f pages/s)" % a["pages_sec"])
		if a.get("dpc", 0.0) >= 8.0:
			out.append("high DPC time (%.1f%%) -> driver/OS latency" % a["dpc"])
		if a.get("gpu_other_3d", 0.0) >= 30.0:
			out.append("other apps use the GPU 3D engine (%.0f%%)" % a["gpu_other_3d"])
	if _os_found_rows == 0 and _os_rows_total > 0:
		out.append("WARNING: OS counters could not match this process, CPU/GPU numbers above are unreliable")
	return out


func _hitch_diag(h: Dictionary) -> Array[String]:
	var w := {}
	if h["ms"] >= 200.0:
		w = _os_window(h["t0"], h["t"])
	var out := _diagnose(PH_MAP[h["dom"]], w, h["ops"])
	var d: Dictionary = h["delta"]
	if h["added_nodes"] >= 50:
		out.append("mass node spawn (%d nodes this frame)" % h["added_nodes"])
	if h["since_scene"] <= 10:
		out.append("right after a scene change")
	if d["vram_mb"] >= 20.0:
		out.append("VRAM jump (%+.0f MB)" % d["vram_mb"])
	if d["resources"] >= 50:
		out.append("many resources created (%+d)" % d["resources"])
	return out


func _stalled_at(t: float) -> bool:
	_mx.lock()
	var hit := false
	for s in _stalls:
		if s["start_t"] < t and s["end_t"] > t - 1.0:
			hit = true
			break
	_mx.unlock()
	return hit


func _phase_row(label: String, a: PackedFloat32Array, total: float) -> String:
	if a.is_empty():
		return ""
	var sorted := a.duplicate()
	sorted.sort()
	var sum := 0.0
	for x in a:
		sum += x
	return "| %s | %.2f | %.2f | %.1f | %.1f | %.1f%% |" % [label, sum / a.size(), _pct(sorted, 99), sorted[sorted.size() - 1], sum / 1000.0, sum / maxf(total, 0.001) * 100.0]


func _sysinfo() -> Array[String]:
	var v := Engine.get_version_info()
	var rd := RenderingServer.get_rendering_device()
	var mem := OS.get_memory_info()
	var o: Array[String] = []
	o.append("- Godot: %s" % v["string"])
	o.append("- Build: %s | run from editor: %s" % ["debug" if OS.is_debug_build() else "release", OS.has_feature("editor")])
	o.append("- OS: %s %s | CPU: %s (%d threads) | RAM total: %.0f MB" % [OS.get_name(), OS.get_version(), OS.get_processor_name(), OS.get_processor_count(), float(mem.get("physical", 0)) / MB])
	o.append("- GPU: %s (%s) | API: %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_video_adapter_vendor(), RenderingServer.get_video_adapter_api_version()])
	o.append("- Renderer setting: %s | actual backend: %s" % [ProjectSettings.get_setting("rendering/renderer/rendering_method"), "RenderingDevice (Forward+/Mobile)" if rd != null else "OpenGL (Compatibility)"])
	o.append("- Window: %s | refresh: %.0f Hz | vsync mode: %d (0 off, 1 on, 2 adaptive, 3 mailbox) | max_fps: %d" % [DisplayServer.window_get_size(), DisplayServer.screen_get_refresh_rate(), DisplayServer.window_get_vsync_mode(), Engine.max_fps])
	o.append("- Physics ticks/s: %d | time_scale: %.2f" % [Engine.physics_ticks_per_second, Engine.time_scale])
	if is_instance_valid(_vp):
		o.append("- 3D viewport: msaa %d | scaling mode %d | scale %.2f" % [_vp.msaa_3d, _vp.scaling_3d_mode, _vp.scaling_3d_scale])
	o.append("- Windows power plan: %s" % _power_plan)
	_mx.lock()
	o.append("- OS counters: %s | columns %d (GPU %d, process-match %d) | rows %d, matched this process in %d" % [_os_status, _os_cols, _os_gpu_cols, _os_proc_cols, _os_rows_total, _os_found_rows])
	_mx.unlock()
	return o


# ------------------------------------------------------------------ report
func _build_report(reason: String) -> String:
	var L: Array[String] = []
	var dur := _t()
	_mx.lock()
	var stalls: Array = _stalls.duplicate()
	_mx.unlock()
	var stall_total := 0.0
	for s in stalls:
		stall_total += s["dur_ms"]

	L.append("# Godot Perf Report (PRO)")
	L.append("")
	L.append("- Exported: %s (%s)" % [Time.get_datetime_string_from_system(), reason])
	L.append("- Session: %.1f s | frames: %d | hitches (>%.0f ms or >%.1fx avg): %d | watchdog stalls (>%.0f ms): %d totalling %.1f s" % [dur, _frame, HITCH_ABS_MS, HITCH_REL_MULT, _hitch_total, STALL_MS, stalls.size(), stall_total / 1000.0])
	L.append("")
	L.append("## Setup")
	L.append_array(_sysinfo())
	L.append("")

	# ---- findings
	L.append("## Auto-diagnosis (heuristic - verify against raw numbers below)")
	if stalls.is_empty():
		L.append("- no stall above %.0f ms was caught by the watchdog" % STALL_MS)
	var by_dur: Array = stalls.duplicate()
	by_dur.sort_custom(func(a, b): return a["dur_ms"] > b["dur_ms"])
	var n_stall := 0
	for s in by_dur:
		n_stall += 1
		if n_stall > 12:
			break
		var w := _os_window(s["start_t"], s["end_t"])
		var dg := _diagnose(s["phase"], w, s["open"])
		L.append("- **%.1f s freeze** at t=%.1fs (scene %s): %s" % [s["dur_ms"] / 1000.0, s["start_t"], _s(s["scene"].get_file()), "; ".join(PackedStringArray(dg))])
		L.append("  - OS during freeze: " + _osl(w))
	if dur > 0.0 and stall_total / 1000.0 / dur > 0.05:
		L.append("- %.0f%% of the whole session was spent frozen" % (stall_total / 10.0 / dur))
	L.append("")

	# ---- frame time + phases
	var n := _frame_ms.size()
	if n > 0:
		var sorted := _frame_ms.duplicate()
		sorted.sort()
		var total := 0.0
		for x in _frame_ms:
			total += x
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
		L.append("### Where frame time goes (per phase)")
		L.append("A phase with a huge max/p99 but small average = occasional stalls in that phase. Render includes vsync wait, so ~frame budget there is normal.")
		L.append("")
		L.append("| phase | avg ms | p99 ms | max ms | total s | share |")
		L.append("|---|---|---|---|---|---|")
		L.append(_phase_row("process (user _process)", _pa_proc, total))
		L.append(_phase_row("after-process (deferred, scene change)", _pa_def, total))
		L.append(_phase_row("render (draw+swap+driver)", _pa_rend, total))
		L.append(_phase_row("frame-start (events/physics/timers)", _pa_pre, total))
		L.append("")

	# ---- stalls
	L.append("## Watchdog stalls (main thread frozen > %.0f ms)" % STALL_MS)
	if stalls.is_empty():
		L.append("- none")
	else:
		L.append("| # | t(s) | duration s | stuck in | scene | open sections | proc CPU avg | GPU3D avg | disk MB/s | RAM free MB |")
		L.append("|---|---|---|---|---|---|---|---|---|---|")
		var si := 0
		for s in stalls:
			si += 1
			var w := _os_window(s["start_t"], s["end_t"])
			var a: Dictionary = w["avg"]
			L.append("| %d | %.1f | %.2f | %s | %s | %s | %.0f%% | %.0f%% | %.1f | %.0f |" % [
				si, s["start_t"], s["dur_ms"] / 1000.0, _s(PHASE_NAMES[s["phase"]]),
				_s(s["scene"].get_file()), _s(", ".join(PackedStringArray(s["open"]))), a["p_cpu"], a["gpu_3d"], a["p_io_mbs"], a["avail_mb"]])
	L.append("")

	# ---- hitches
	var hs: Array = _hitches.duplicate()
	hs.sort_custom(func(a, b): return a["t"] < b["t"])
	L.append("## Hitches (chronological, %d kept of %d)" % [hs.size(), _hitch_total])
	L.append("phases = process / deferred / render / frame-start in ms. dominant = phase with the most time in that frame.")
	L.append("")
	L.append("| # | t(s) | ms | scene | frames since scene chg | phases ms | dominant | rCPU | rGPU | draws | +nodes | note |")
	L.append("|---|---|---|---|---|---|---|---|---|---|---|---|")
	var idx := 0
	for h in hs:
		idx += 1
		var s: Dictionary = h["snap"]
		var ph: Array = h["ph"]
		var dg := _hitch_diag(h)
		L.append("| %d | %.1f | %.1f | %s | %d | %.0f/%.0f/%.0f/%.0f | %s | %.1f | %.1f | %d | %d | %s |" % [
			idx, h["t"], h["ms"], _s(h["scene"].get_file()), h["since_scene"], ph[0], ph[1], ph[2], ph[3],
			PH_SHORT[h["dom"]], s["render_cpu_ms"], s["render_gpu_ms"], s["draw_calls"], h["added_nodes"], _s(dg[0] if dg.size() > 0 else "")])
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
			L.append("- first gaps: " + ", ".join(PackedStringArray(shown)) + "  (similar numbers = periodic cause)")
		L.append("")

	# ---- worst hitch detail
	var worst: Array = _hitches.duplicate()
	worst.sort_custom(func(a, b): return a["ms"] > b["ms"])
	L.append("## Worst hitches - detail")
	for i in mini(15, worst.size()):
		var h: Dictionary = worst[i]
		var s: Dictionary = h["snap"]
		var d: Dictionary = h["delta"]
		var ph: Array = h["ph"]
		L.append("")
		L.append("### %d. %.1f ms at t=%.1fs (frame %d)" % [i + 1, h["ms"], h["t"], h["frame"]])
		L.append("- scene: %s (%d frames after scene change)" % [h["scene"], h["since_scene"]])
		L.append("- phases: process %.1f | deferred %.1f | render %.1f | frame-start %.1f ms  (dominant: %s)" % [ph[0], ph[1], ph[2], ph[3], PH_SHORT[h["dom"]]])
		L.append("- godot monitors: proc %.1f | phys %.1f | render cpu %.1f gpu %.1f (0 = unsupported)" % [s["proc_ms"], s["phys_ms"], s["render_cpu_ms"], s["render_gpu_ms"]])
		L.append("- render: draws %d | objects %d | primitives %d | vram %.0f MB (tex %.0f, buf %.0f)" % [s["draw_calls"], s["objects_drawn"], s["prims"], s["vram_mb"], s["tex_mb"], s["buf_mb"]])
		L.append("- delta vs previous sample: nodes %+d, objects %+d, resources %+d, vram %+.1f MB, mem %+.1f MB" % [d["nodes"], d["objects"], d["resources"], d["vram_mb"], d["mem_mb"]])
		L.append("- totals: nodes %d | orphans %d | resources %d | mem %.0f MB" % [s["nodes"], s["orphans"], s["resources"], s["mem_mb"]])
		if h["added_nodes"] > 0:
			L.append("- nodes added during this frame: %d (%s)" % [h["added_nodes"], _top(h["added_classes"], 6)])
		if not h["added_scenes"].is_empty():
			L.append("- scenes instanced: " + ", ".join(PackedStringArray(h["added_scenes"])))
		if not h["ops"].is_empty():
			L.append("- slow ops: " + "; ".join(PackedStringArray(h["ops"])))
		if h["ms"] >= 200.0:
			L.append("- OS during hitch: " + _osl(_os_window(h["t0"], h["t"])))
		L.append("- diagnosis: " + "; ".join(PackedStringArray(_hitch_diag(h))))
	L.append("")

	# ---- marks
	L.append("## F9 / manual marks (felt freezes)")
	if _marks.is_empty():
		L.append("- none")
	else:
		L.append("| t(s) | label | scene | worst frame in prior 4s | fps | nodes | draws | vram MB | latest OS: proc CPU / GPU3D |")
		L.append("|---|---|---|---|---|---|---|---|---|")
		for m in _marks:
			var s: Dictionary = m["snap"]
			var o: Dictionary = m["os"]
			L.append("| %.1f | %s | %s | %.1f ms | %.0f | %d | %d | %.0f | %.0f%% / %.0f%% |" % [m["t"], _s(m["label"]), _s(m["scene"].get_file()), m["worst_4s"], s["fps"], s["nodes"], s["draw_calls"], s["vram_mb"], o.get("p_cpu", 0.0), o.get("gpu_3d", 0.0)])
	L.append("")

	# ---- scene changes
	L.append("## Scene changes")
	if _scene_changes.is_empty():
		L.append("- none")
	for sc in _scene_changes:
		L.append("- t=%.1fs frame %d: %s -> %s" % [sc["t"], sc["frame"], sc["from"].get_file(), sc["to"].get_file()])
	L.append("")

	# ---- slow ops / sections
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
		var ents: Array = snap["entries"].values()
		ents.sort_custom(func(a, b): return a["count"] > b["count"])
		for e in ents.slice(0, 30):
			L.append("- x%d [%s] first t=%.1fs last t=%.1fs: %s" % [e["count"], e["type"], e["first_t"], e["last_t"], e["text"]])
		L.append("")

	# ---- growth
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

	# ---- OS timeline (continuous, even during freezes)
	_mx.lock()
	var rows: Array = _os_rows.duplicate()
	_mx.unlock()
	L.append("## OS timeline (1 s rows, keeps sampling during freezes)")
	if rows.is_empty():
		L.append("- no OS counter rows (see 'OS counters' line in Setup)")
	else:
		L.append("| t(s) | main thread | system CPU % | proc CPU % | GPU3D game % | GPU3D others % | GPU mem game MB | disk read MB/s | proc IO MB/s | RAM free MB | faults/s | DPC % |")
		L.append("|---|---|---|---|---|---|---|---|---|---|---|---|")
		var stride := maxi(1, int(ceil(rows.size() / 300.0)))
		var i := 0
		while i < rows.size():
			var r: Dictionary = rows[i]
			L.append("| %.0f | %s | %.0f | %.0f | %.0f | %.0f | %.0f | %.1f | %.1f | %.0f | %.0f | %.1f |" % [
				r["t"], "**FROZEN**" if _stalled_at(r["t"]) else "ok", r["cpu_total"], r["p_cpu"], r["gpu_3d"], r["gpu_other_3d"],
				r["gpu_mem_mb"], r["disk_read_mbs"], r["p_io_mbs"], r["avail_mb"], r["p_faults"], r["dpc"]])
			i += stride
		if stride > 1:
			L.append("(showing every %dth row)" % stride)
	L.append("")

	# ---- godot timeline
	L.append("## Godot timeline (%.0f s samples; gaps = main thread was frozen)" % SAMPLE_INTERVAL)
	L.append("| t(s) | scene | fps | worst ms | nodes | orphans | resources | mem MB | vram MB | draws |")
	L.append("|---|---|---|---|---|---|---|---|---|---|")
	var stride2 := maxi(1, int(ceil(_samples.size() / 240.0)))
	var j := 0
	while j < _samples.size():
		var s: Dictionary = _samples[j]
		L.append("| %.0f | %s | %.0f | %.1f | %d | %d | %d | %.0f | %.0f | %d |" % [
			s["t"], _s(s["scene"]), 1000.0 / maxf(s["avg_ms"], 0.001), s["worst_ms"], s["nodes"], s["orphans"],
			s["resources"], s["mem_mb"], s["vram_mb"], s["draw_calls"]])
		j += stride2
	if stride2 > 1:
		L.append("(showing every %dth sample)" % stride2)
	return "\n".join(PackedStringArray(L))
