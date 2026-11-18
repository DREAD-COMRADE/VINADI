## ==============================================================================
## VINADI — LIGHTMAP BAKE & UV2 SETUP TOOL
## Follows official Godot documentation best practices:
## https://docs.godotengine.org/en/stable/tutorials/3d/global_illumination/using_lightmap_gi.html
##
## HOW TO USE:
##   1. Open world.scn in Godot Editor.
##   2. In Script Editor, open tools/setup_lightmap.gd.
##   3. Click File -> Run (or Ctrl+Shift+X / play button in Script Editor).
##   4. Watch the Output panel.
##   5. Press Ctrl+S to save world.scn.
##   6. Select LightmapGI in the Scene dock, or click:
##      Scene -> Lightmap Baking -> Bake Lightmaps.
## ==============================================================================
@tool
extends EditorScript

# ── QUALITY & LIGHT-LEAK PREVENTION SETTINGS (Docs Best Practices) ────────────

## SET TO TRUE TO RUN DIAGNOSTIC ISOLATION TEST:
## High Quality, 0 Bounces, No Denoiser, No Supersampling, Directional OFF.
## Isolates pure direct lighting to verify whether blotches come from bounces or denoiser.
const USE_DIAGNOSTIC_MODE: bool = false

## Base texel size (meters per texel) used when generating UV2 for ArrayMeshes.
## Smaller = more UV space per polygon. 0.025 gives ~82x82 texels per wall (vs 26x26 before),
## eliminating the low-resolution bilinear blob stretching entirely.
const UNWRAP_TEXEL_SIZE: float = 0.025

## LightmapGI global texel scale multiplier (Godot 4.7+).
## 2.0 doubles atlas resolution per surface, eliminating soft blobs.
const LM_TEXEL_SCALE: float = 2.0

## Bake quality: Ultra provides a huge jump in sample count, eliminating noisy patches.
const LM_BAKE_QUALITY: LightmapGI.BakeQuality = LightmapGI.BAKE_QUALITY_ULTRA

## Indirect light bounces (2 is optimal for indoor corridors).
const LM_BOUNCES: int = 0 if USE_DIAGNOSTIC_MODE else 2

## Indirect bounce energy multiplier (0.35 - 0.5 prevents radioactive blowout).
const LM_BOUNCE_INDIRECT_ENERGY: float = 0.35

## Whether to use directional lightmaps. Kept OFF for Web & Compatibility (GLES3)
## to avoid driver texture allocation issues and save VRAM.
const LM_DIRECTIONAL: bool = false

## Texture-based bounces.
const LM_USE_TEXTURE_FOR_BOUNCES: bool = true

## Supersampling renders lightmap at higher res before downsampling.
const LM_SUPERSAMPLING: bool = false if USE_DIAGNOSTIC_MODE else true
const LM_SUPERSAMPLING_FACTOR: float = 2.0

## Denoiser: Strength 0.3 cleans noise effectively without creating watercolor smear.
const LM_USE_DENOISER: bool = false if USE_DIAGNOSTIC_MODE else true
const LM_DENOISER_STRENGTH: float = 0.3
const LM_DENOISER_RANGE: int = 10

## Probe grid subdivision for dynamic objects (slide_door, player).
const LM_PROBE_SUBDIV: LightmapGI.GenerateProbes = LightmapGI.GENERATE_PROBES_SUBDIV_8

## Ray offset for computing shadows. Default 0.0005 prevents shadow acne and leaks.
const LM_BIAS: float = 0.0005

## Maximum light energy allowed for baking. Real-time lights with 4.0 - 6.5 energy
## cause massive overexposure in baked lightmaps. Normalizing them to <= 1.8 keeps
## the mood dark, atmospheric, and properly exposed.
const MAX_BAKE_LIGHT_ENERGY: float = 1.8

## Indirect energy multiplier on individual lights (caps AreaLights from 5.45 down to 0.3).
const TARGET_LIGHT_INDIRECT_ENERGY: float = 0.3

## Atlas texture size. 4096 is standard.
const LM_MAX_TEX_SIZE: int = 4096


func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[LightmapSetup] ERROR: No scene is currently open in the editor. Open world.scn first.")
		return

	print("")
	print("======================================================================")
	print("   VINADI — LightmapGI & UV2 Preparation (Official Docs Standard)")
	print("======================================================================")

	# ── STEP 1: GENERATE UV2 FOR ALL UNIQUE ARRAYMESHES ───────────────────────
	print(">> Step 1: Unwrapping UV2 for all ArrayMeshes in scene...")
	var unique_meshes := {}
	_collect_unique_meshes(scene_root, unique_meshes)

	var unwrapped_count := 0
	var already_unwrapped := 0
	var failed_unwrap := 0

	for m in unique_meshes.keys():
		var am: ArrayMesh = m
		var has_uv2 := false
		if am.get_surface_count() > 0:
			var arr := am.surface_get_arrays(0)
			if arr[Mesh.ARRAY_TEX_UV2] != null and arr[Mesh.ARRAY_TEX_UV2].size() > 0:
				has_uv2 = true

		if has_uv2:
			already_unwrapped += 1
		else:
			var err := am.lightmap_unwrap(Transform3D.IDENTITY, UNWRAP_TEXEL_SIZE)
			if err == OK:
				unwrapped_count += 1
			else:
				failed_unwrap += 1
				push_warning("Failed to unwrap mesh: Error %d" % err)

	print("   Unique meshes found:        %d" % unique_meshes.size())
	print("   UV2 newly generated:        %d" % unwrapped_count)
	print("   UV2 already present:        %d" % already_unwrapped)
	if failed_unwrap > 0:
		print("   UV2 unwrap failures:        %d" % failed_unwrap)

	# ── STEP 2: CONFIGURE MESH GI MODES & DYNAMIC OBJECTS ─────────────────────
	print("\n>> Step 2: Configuring MeshInstance3D GI Modes...")
	var static_meshes := 0
	var dynamic_meshes := 0

	_configure_meshes(scene_root, static_meshes, dynamic_meshes)
	print("   Static meshes (GI_MODE_STATIC):   %d" % static_meshes)
	print("   Dynamic meshes (GI_MODE_DYNAMIC): %d (includes moving slide_door)" % dynamic_meshes)

	# ── STEP 3: CONFIGURE ALL LIGHTS FOR BAKING ───────────────────────────────
	print("\n>> Step 3: Configuring Lights...")
	var lights_configured := 0
	_configure_lights(scene_root, lights_configured)
	print("   Lights set to BAKE_STATIC:  %d (with shadow_enabled = true for baking)" % lights_configured)

	# ── STEP 4: SETUP / UPDATE LIGHTMAPGI NODE ────────────────────────────────
	print("\n>> Step 4: Configuring LightmapGI (Anti-Leak & Probes)...")
	var lmgi: LightmapGI = null
	for child in scene_root.get_children():
		if child is LightmapGI:
			lmgi = child
			break

	if not lmgi:
		lmgi = LightmapGI.new()
		lmgi.name = "LightmapGI"
		scene_root.add_child(lmgi)
		lmgi.owner = scene_root
		print("   [+] Created new LightmapGI node at scene root.")
	else:
		print("   [i] Existing LightmapGI node found and updated.")

	# Apply Anti-Leak and Performance Settings
	lmgi.quality = LM_BAKE_QUALITY
	lmgi.bounces = LM_BOUNCES
	lmgi.bounce_indirect_energy = LM_BOUNCE_INDIRECT_ENERGY
	lmgi.directional = LM_DIRECTIONAL
	lmgi.texel_scale = LM_TEXEL_SCALE
	lmgi.max_texture_size = LM_MAX_TEX_SIZE
	lmgi.bias = LM_BIAS

	# Anti-leak options from documentation
	lmgi.supersampling = LM_SUPERSAMPLING
	lmgi.supersampling_factor = LM_SUPERSAMPLING_FACTOR
	lmgi.use_texture_for_bounces = LM_USE_TEXTURE_FOR_BOUNCES
	lmgi.interior = true # Indoor facility — no sky rays
	lmgi.environment_mode = LightmapGI.ENVIRONMENT_MODE_DISABLED # Prevents sky leaks
	lmgi.generate_probes_subdiv = LM_PROBE_SUBDIV # Generates probes for dynamic slide_door & player
	lmgi.use_denoiser = LM_USE_DENOISER
	lmgi.denoiser_strength = LM_DENOISER_STRENGTH
	lmgi.denoiser_range = LM_DENOISER_RANGE

	print("   Mode:                       %s" % ("DIAGNOSTIC (0 Bounces, No Denoiser)" if USE_DIAGNOSTIC_MODE else "PRODUCTION"))
	print("   Quality:                    %s" % (["Low", "Medium", "High", "Ultra"][int(LM_BAKE_QUALITY)]))
	print("   Texel Scale:                %.2f (200%% density)" % LM_TEXEL_SCALE)
	print("   Bounces:                    %d (indirect scale: %.2f)" % [LM_BOUNCES, LM_BOUNCE_INDIRECT_ENERGY])
	print("   Directional:                %s (avoids GLES3 driver texture crash)" % str(LM_DIRECTIONAL))
	print("   Supersampling:              %s" % (str(LM_SUPERSAMPLING) if not USE_DIAGNOSTIC_MODE else "OFF (Diagnostic)"))
	print("   Denoiser:                   %s" % (("ON (str: %.1f, range: %d)" % [LM_DENOISER_STRENGTH, LM_DENOISER_RANGE]) if LM_USE_DENOISER else "OFF (Diagnostic)"))
	print("   Interior Mode:              ENABLED (No sky light leaks)")
	print("   Environment Mode:           DISABLED")
	print("   Light Probes:               SUBDIV %d (Lights slide_door & Player)" % int(LM_PROBE_SUBDIV))

	print("\n======================================================================")
	print("   SETUP COMPLETE!")
	print("   NEXT STEPS:")
	print("   1. Press Ctrl+S to save world.scn.")
	print("   2. Go to Scene -> Lightmap Baking -> Bake Lightmaps.")
	print("======================================================================\n")


func _collect_unique_meshes(node: Node, dict: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh is ArrayMesh:
			dict[mi.mesh] = true
	for child in node.get_children():
		_collect_unique_meshes(child, dict)


func _configure_meshes(node: Node, static_count: int, dynamic_count: int) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var is_dynamic := false

		# Check if this node is the moving slide door or part of it
		var n_name := node.name.to_lower()
		var p_name := node.get_parent().name.to_lower() if node.get_parent() else ""
		var scr = node.get_script()
		var p_scr = node.get_parent().get_script() if node.get_parent() else null

		if (scr and "DoorController" in scr.resource_path) or (p_scr and "DoorController" in p_scr.resource_path):
			is_dynamic = true
		elif n_name == "slide_door" or (p_name == "slide_door" and not "frame" in n_name):
			is_dynamic = true

		if is_dynamic:
			# Dynamic moving objects must NOT be baked statically
			mi.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
			dynamic_count += 1
			print("   [DYNAMIC] Set %s to GI_MODE_DYNAMIC (will be lit by light probes)" % node.get_path())
		else:
			# All other geometry is static
			mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
			static_count += 1

	for child in node.get_children():
		_configure_meshes(child, static_count, dynamic_count)


func _configure_lights(node: Node, count: int) -> void:
	if node is Light3D:
		var light := node as Light3D
		light.light_bake_mode = Light3D.BAKE_STATIC
		# Ensure shadows are enabled so lightmapper bakes shadows and doesn't leak through walls
		light.shadow_enabled = true

		# Balance light energies for baking:
		# In unbaked real-time lighting, lights had energy 4.0-6.4 to fake ambient lighting.
		# When baked with bounces, this causes massive yellow blowout.
		if light.light_energy > MAX_BAKE_LIGHT_ENERGY:
			light.light_energy = MAX_BAKE_LIGHT_ENERGY

		# Cap indirect energy (AreaLights were set to 5.45, multiplying into a nuclear glow)
		light.light_indirect_energy = TARGET_LIGHT_INDIRECT_ENERGY

		count += 1

	for child in node.get_children():
		_configure_lights(child, count)
