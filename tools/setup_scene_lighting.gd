## ===========================================================================
## VINADI — Balanced Emissive Lightmap Setup (#e8a94f Amber)
## Dialed-in atmospheric sci-fi lighting (eliminates overexposure/blowout):
##   - ZERO Light3D nodes (100% emissive mesh baking)
##   - Balanced emission multipliers (dialed down from 28-30 blowout):
##       * cieling_prop:   10.0 (Surface 0, #e8a94f) -> soft amber ceiling wash
##       * light_2:         9.0 (Surface 1, #e8a94f) -> clean corridor illumination
##       * cieling_prop_2: 10.0 (Surface 0, #e8a94f)
##   - LightmapGI: 2 bounces, 0.75 bounce indirect energy, denoiser 0.6
## ===========================================================================
@tool
extends EditorScript

const AMBER_COLOR := Color("e8a94f") # Color(0.9098, 0.6627, 0.3098, 1.0)

func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[EmissiveSetup] No scene open. Open world.scn first.")
		return
	execute_setup(scene_root)

static func execute_setup(scene_root: Node) -> void:
	print("")
	print("======================================================================")
	print("   VINADI — Balanced Emissive Lighting (Atmospheric #e8a94f)")
	print("======================================================================")

	# ── 1. REMOVE ALL LIGHT3D NODES ──────────────────────────────────────────
	var light_parent := scene_root.find_child("Light", true, false)
	var removed_lights := 0
	if light_parent:
		for c in light_parent.get_children():
			light_parent.remove_child(c)
			c.queue_free()
			removed_lights += 1
		print("  [x] Removed all %d lights under 'Light' (pure emissive mode)" % removed_lights)

	for child in scene_root.get_children():
		if child is Light3D:
			scene_root.remove_child(child)
			child.queue_free()
			print("  [x] Removed loose light: ", child.name)

	# ── 2. UNWRAP UV2 ON ALL EMISSIVE FIXTURE MESHES ─────────────────────────
	var unwrapped_emissive := 0
	var processed_meshes := {}
	for group_name in ["cieling_prop", "light_2", "cieling_prop_2"]:
		var grp := scene_root.find_child(group_name, true, false)
		if grp:
			for c in grp.get_children():
				if c is MeshInstance3D:
					var mi := c as MeshInstance3D
					if mi.mesh and mi.mesh is ArrayMesh and not processed_meshes.has(mi.mesh):
						processed_meshes[mi.mesh] = true
						var am := mi.mesh as ArrayMesh
						var has_uv2 := false
						if am.get_surface_count() > 0:
							var arr := am.surface_get_arrays(0)
							if arr[Mesh.ARRAY_TEX_UV2] != null and arr[Mesh.ARRAY_TEX_UV2].size() > 0:
								has_uv2 = true
						if not has_uv2:
							var err := am.lightmap_unwrap(Transform3D.IDENTITY, 0.05)
							if err == OK:
								unwrapped_emissive += 1
								print("  [+] Generated lightmap UV2 for emissive mesh: '%s'" % am.resource_name)
							else:
								push_warning("Failed to unwrap emissive mesh %s: Error %d" % [am.resource_name, err])

	# ── 3. CALIBRATED EMISSIVE FIXTURE VALUES (#e8a94f AMBER) ─────────────────
	# Ceiling fixtures: 10.0 (dialed down from 30.0 blowout to atmospheric wash)
	var cp_group := scene_root.find_child("cieling_prop", true, false)
	var cp_count := 0
	if cp_group:
		for c in cp_group.get_children():
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
				var mat := mi.get_surface_override_material(0)
				if not mat and mi.mesh and mi.mesh.get_surface_count() > 0:
					mat = mi.mesh.surface_get_material(0)
				if mat is StandardMaterial3D:
					mat.emission_enabled = true
					mat.emission = AMBER_COLOR
					mat.emission_energy_multiplier = 10.0 # Calibrated sweet spot
					cp_count += 1
		print("  [+] cieling_prop: %d fixtures set to #e8a94f (energy 10.0, STATIC)" % cp_count)

	# Wall / pillar corridor lamps: 9.0 (dialed down from 28.0 to eliminate wall blowout)
	var l2_group := scene_root.find_child("light_2", true, false)
	var l2_count := 0
	if l2_group:
		for c in l2_group.get_children():
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
				var mat := mi.get_surface_override_material(1)
				if not mat and mi.mesh and mi.mesh.get_surface_count() > 1:
					mat = mi.mesh.surface_get_material(1)
				if mat is StandardMaterial3D:
					mat.emission_enabled = true
					mat.emission = AMBER_COLOR
					mat.emission_energy_multiplier = 9.0 # Calibrated sweet spot
					l2_count += 1
		print("  [+] light_2: %d fixtures set to #e8a94f (energy 9.0, STATIC)" % l2_count)

	var cp2_group := scene_root.find_child("cieling_prop_2", true, false)
	var cp2_count := 0
	if cp2_group:
		for c in cp2_group.get_children():
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
				var mat := mi.get_surface_override_material(0)
				if not mat and mi.mesh and mi.mesh.get_surface_count() > 0:
					mat = mi.mesh.surface_get_material(0)
				if mat is StandardMaterial3D:
					mat.emission_enabled = true
					mat.emission = AMBER_COLOR
					mat.emission_energy_multiplier = 10.0
					cp2_count += 1
		if cp2_count > 0:
			print("  [+] cieling_prop_2: %d fixtures set to #e8a94f (energy 10.0, STATIC)" % cp2_count)

	# ── 4. LIGHTMAPGI CRANKED TO ULTRA QUALITY ───────────────────────────────
	var lmgi: LightmapGI = scene_root.find_child("LightmapGI", true, false) as LightmapGI
	if not lmgi:
		lmgi = LightmapGI.new()
		lmgi.name = "LightmapGI"
		scene_root.add_child(lmgi)
		lmgi.owner = scene_root

	lmgi.quality = LightmapGI.BAKE_QUALITY_ULTRA # Maximum sample density per texel
	lmgi.bounces = 2                             # Clean 2-bounce GI
	lmgi.bounce_indirect_energy = 0.75           # Balanced amber brightness
	lmgi.supersampling = true                    # Sub-texel ray distribution for smooth gradients
	lmgi.supersampling_factor = 2.0
	lmgi.texel_scale = 1.5                       # 150% texel density (eliminates polygon tile seams)
	lmgi.use_denoiser = true
	lmgi.denoiser_strength = 0.4                 # Moderate denoiser preserves contact detail
	lmgi.denoiser_range = 10
	lmgi.directional = false                     # Rock-solid GLES3 / Web compatibility
	lmgi.use_texture_for_bounces = true
	lmgi.interior = true
	lmgi.environment_mode = LightmapGI.ENVIRONMENT_MODE_DISABLED
	lmgi.generate_probes_subdiv = LightmapGI.GENERATE_PROBES_SUBDIV_8
	lmgi.bias = 0.0005
	lmgi.max_texture_size = 4096
	print("  [+] LightmapGI: ULTRA Quality, 1.5x Texel Scale, 2.0x Supersampling, Bounces=2, Indirect=0.75")

	print("----------------------------------------------------------------------")
	print(">> SETUP COMPLETE (Ultra Quality Emissive Mode):")
	print("   - Quality: ULTRA (maximum ray samples per texel)")
	print("   - Texel Scale: 1.5 (eliminates polygon blockiness / seams)")
	print("   - Supersampling: 2.0x (sub-pixel ray antialiasing)")
	print("   - cieling_prop: energy 10.0 (#e8a94f)")
	print("   - light_2:      energy 9.0 (#e8a94f)")
	print("   - LightmapGI: 2 bounces, 0.75 indirect energy, denoiser 0.4")
	print("======================================================================")
	print("NEXT STEPS:")
	print("   1. Press Ctrl+S to save world.scn.")
	print("   2. Go to: Scene -> Lightmap Baking -> Bake Lightmaps.")
	print("   3. Close and reopen Godot after bake (clears GLES3 texture cache).")
	print("======================================================================\n")
