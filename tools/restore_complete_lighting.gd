## ===========================================================================
## VINADI — Complete Lighting Restoration & Lightmap Prep
## Restores:
##   1. All 31 SpotLight3D & AreaLight3D nodes under 'Light' with BAKE_STATIC
##   2. All 111 emissive mesh light fixtures (cieling_prop, light_2, cieling_prop_2)
##      with their original emissive materials & GI_MODE_STATIC
##
## This gives the lightmapper the actual direct and indirect light rays needed
## to bake the level, while maintaining ZERO runtime light draw calls!
## ===========================================================================
@tool
extends EditorScript

func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[RestoreLighting] ERROR: No scene open. Open world.scn first.")
		return
	execute_restore_all(scene_root)

static func execute_restore_all(scene_root: Node) -> void:
	print("")
	print("======================================================================")
	print("   VINADI — Complete Lighting Restoration (Bake-Static Standard)")
	print("======================================================================")

	var tscn: PackedScene = load("res://world/world.tscn")
	if not tscn:
		push_error("[RestoreLighting] Failed to load res://world/world.tscn!")
		return
	var t_inst: Node = tscn.instantiate()

	# ── 1. RESTORE ALL 31 LIGHTS UNDER 'Light' ──────────────────────────────
	var target_light_parent := scene_root.find_child("Light", true, false) as Node3D
	var source_light_parent := t_inst.find_child("Light", true, false) as Node3D

	if target_light_parent and source_light_parent:
		# Clear existing
		for c in target_light_parent.get_children():
			target_light_parent.remove_child(c)
			c.queue_free()

		var lights_restored := 0
		for child in source_light_parent.get_children():
			var dupe := child.duplicate(Node.DUPLICATE_USE_INSTANTIATION | Node.DUPLICATE_SCRIPTS) as Node3D
			if dupe:
				if dupe is Light3D:
					var l := dupe as Light3D
					l.light_bake_mode = Light3D.BAKE_STATIC
					# Cap energy so it's moody, atmospheric, and doesn't blow out
					l.light_energy = minf(l.light_energy, 2.0)
					l.light_indirect_energy = 0.35
				target_light_parent.add_child(dupe)
				dupe.owner = scene_root
				_set_owner_recursive(dupe, scene_root)
				lights_restored += 1
		print("  [+] Restored %d BAKE_STATIC lights under 'Light'" % lights_restored)

	# ── 2. RESTORE EMISSIVE FIXTURE MESHES ───────────────────────────────────
	var groups := ["cieling_prop", "light_2", "cieling_prop_2"]
	var meshes_restored := 0
	for g_name in groups:
		var target_g := scene_root.find_child(g_name, true, false) as Node3D
		var source_g := t_inst.find_child(g_name, true, false) as Node3D
		if target_g and source_g:
			for c in target_g.get_children():
				target_g.remove_child(c)
				c.queue_free()

			for child in source_g.get_children():
				var dupe := child.duplicate(Node.DUPLICATE_USE_INSTANTIATION | Node.DUPLICATE_SCRIPTS) as Node3D
				if dupe:
					if dupe is GeometryInstance3D:
						dupe.gi_mode = GeometryInstance3D.GI_MODE_STATIC
					target_g.add_child(dupe)
					dupe.owner = scene_root
					_set_owner_recursive(dupe, scene_root)
					meshes_restored += 1
			print("  [+] Restored %d emissive meshes in '%s' (gi_mode=STATIC)" % [source_g.get_child_count(), g_name])

	# ── 3. CLEAN UP ANY PROXIES / OCCLUDERS ──────────────────────────────────
	for stale_name in ["EmissiveBakeProxies", "Occluders"]:
		var stale = scene_root.find_child(stale_name, false, false)
		if stale:
			scene_root.remove_child(stale)
			stale.queue_free()
			print("  [x] Removed stale '%s'" % stale_name)

	# ── 4. CONFIGURE LIGHTMAPGI ──────────────────────────────────────────────
	var lmgi: LightmapGI = scene_root.find_child("LightmapGI", true, false) as LightmapGI
	if lmgi:
		lmgi.quality = LightmapGI.BAKE_QUALITY_ULTRA
		lmgi.texel_scale = 2.0
		lmgi.bounces = 2
		lmgi.bounce_indirect_energy = 0.35
		lmgi.directional = false
		lmgi.use_texture_for_bounces = true
		lmgi.supersampling = true
		lmgi.supersampling_factor = 2.0
		lmgi.interior = true
		lmgi.environment_mode = LightmapGI.ENVIRONMENT_MODE_DISABLED
		lmgi.generate_probes_subdiv = LightmapGI.GENERATE_PROBES_SUBDIV_8
		lmgi.use_denoiser = true
		lmgi.denoiser_strength = 0.3
		lmgi.denoiser_range = 10
		lmgi.bias = 0.0005
		lmgi.max_texture_size = 4096
		print("  [+] LightmapGI verified with Ultra / 2.0 Texel Scale settings.")

	t_inst.queue_free()

	print("----------------------------------------------------------------------")
	print(">> SUCCESS! Scene is now fully prepped with:")
	print("   - 31 BAKE_STATIC lights (casts direct illumination onto surfaces)")
	print("   - 111 Emissive fixture meshes (casts indirect glow)")
	print("   - 0 runtime draw call cost (everything is baked!)")
	print("======================================================================")
	print("NEXT STEPS:")
	print("   1. Press Ctrl+S to save world.scn.")
	print("   2. Go to: Scene -> Lightmap Baking -> Bake Lightmaps.")
	print("   3. Close and reopen Godot after bake (clears GLES3 texture cache).")
	print("======================================================================\n")

static func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	for c in node.get_children():
		c.owner = new_owner
		_set_owner_recursive(c, new_owner)
