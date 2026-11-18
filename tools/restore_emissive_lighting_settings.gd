## ===========================================================================
## VINADI — Restore Emissive Power & Lightmap Bounce Settings
## Fixes dark scene by restoring:
##   1. light_2 emission energy back to 22.0 (was accidentally reset to 2.5)
##   2. cieling_prop emission energy to 12.0 (for high 8m ceilings)
##   3. LightmapGI bounces = 3 and bounce_indirect_energy = 1.0 (was throttled to 0.35)
##   4. LightmapGI directional = true (directional normal illumination)
## ===========================================================================
@tool
extends EditorScript

func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[RestoreEmissive] No scene open. Open world.scn first.")
		return
	execute_restore_emissive_power(scene_root)

static func execute_restore_emissive_power(scene_root: Node) -> void:
	print("")
	print("======================================================================")
	print("   VINADI — Restoring Emissive Lighting Power")
	print("======================================================================")

	# 1. Update light_2 emission energy (restore from 2.5 back to 20.0)
	var l2_group := scene_root.find_child("light_2", true, false)
	var l2_count := 0
	if l2_group:
		for c in l2_group.get_children():
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				# Surface 1 is the yellow emitter
				var mat := mi.get_surface_override_material(1)
				if not mat and mi.mesh and mi.mesh.get_surface_count() > 1:
					mat = mi.mesh.surface_get_material(1)
				if mat is StandardMaterial3D:
					mat.emission_enabled = true
					mat.emission = Color(1.0, 0.94, 0.1, 1.0) # Yellow warm light
					mat.emission_energy_multiplier = 20.0 # Restored from 2.5!
					l2_count += 1
		print("  [+] light_2: Updated %d lights to energy 20.0 (full corridor power)" % l2_count)

	# 2. Update cieling_prop emission energy (boost for high ceilings)
	var cp_group := scene_root.find_child("cieling_prop", true, false)
	var cp_count := 0
	if cp_group:
		for c in cp_group.get_children():
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				# Surface 0 is the bulb
				var mat := mi.get_surface_override_material(0)
				if not mat and mi.mesh and mi.mesh.get_surface_count() > 0:
					mat = mi.mesh.surface_get_material(0)
				if mat is StandardMaterial3D:
					mat.emission_enabled = true
					mat.emission = Color(1.0, 0.78, 0.45, 1.0) # Warm bulb
					mat.emission_energy_multiplier = 14.0 # Boosted so light reaches the floor
					cp_count += 1
		print("  [+] cieling_prop: Updated %d ceiling fixtures to energy 14.0" % cp_count)

	# 3. Restore LightmapGI Bounce Settings (Un-throttle indirect light)
	var lmgi: LightmapGI = scene_root.find_child("LightmapGI", true, false) as LightmapGI
	if lmgi:
		lmgi.bounces = 3                      # Restored from 2 back to 3
		lmgi.bounce_indirect_energy = 1.0      # RESTORED FROM 0.35 BACK TO 1.0! (Full 100% bounce power)
		lmgi.quality = LightmapGI.BAKE_QUALITY_HIGH
		lmgi.directional = true                # Restored to true for directional normal lighting
		lmgi.texel_scale = 1.0                # 1.0 standard density
		lmgi.use_texture_for_bounces = true
		lmgi.interior = true
		lmgi.environment_mode = LightmapGI.ENVIRONMENT_MODE_DISABLED
		lmgi.generate_probes_subdiv = LightmapGI.GENERATE_PROBES_SUBDIV_8
		lmgi.use_denoiser = true
		lmgi.denoiser_strength = 0.15
		lmgi.denoiser_range = 10
		lmgi.bias = 0.0005
		lmgi.max_texture_size = 4096
		print("  [+] LightmapGI: Restored bounces=3, bounce_indirect_energy=1.0, directional=true")

	print("----------------------------------------------------------------------")
	print(">> EMISSIVE POWER RESTORED:")
	print("   - light_2: energy 20.0 (was dropped to 2.5)")
	print("   - cieling_prop: energy 14.0 (was 6.0)")
	print("   - LightmapGI bounce indirect energy: 1.0 (was throttled to 0.35)")
	print("   - LightmapGI bounces: 3 (fills rooms with ambient bounced light)")
	print("======================================================================")
	print("NEXT STEPS:")
	print("   1. Press Ctrl+S to save world.scn.")
	print("   2. Go to: Scene -> Lightmap Baking -> Bake Lightmaps.")
	print("   3. Close and reopen Godot after bake.")
	print("======================================================================\n")
