## ===========================================================================
## VINADI — Lightmap Bake Setup Tool
## HOW TO RUN:
##   1. Open world.scn in the Godot editor
##   2. Script Editor → File → Open → tools/setup_lightmap.gd
##   3. File → Run   (or the ▶ button in Script Editor toolbar)
##   4. Check Output panel for the report
##   5. Ctrl+S to save the scene
##   6. Scene → Lightmap Baking → Bake Lightmaps
##
## WHAT IT DOES:
##   - Sets every Light3D   → light_bake_mode = BAKE_STATIC
##   - Sets every MeshInstance3D → gi_mode = GI_MODE_STATIC
##     (Godot auto-generates UV2 per-instance during bake — no manual unwrap needed)
##   - Adds a LightmapGI node configured for this scene if one doesn't exist
##   - Disables shadow casting on all lights (shadows baked into texture)
## ===========================================================================
@tool
extends EditorScript

## ── Tweak these before running ──────────────────────────────────────────────
## Texel size: smaller = higher resolution lightmap, larger file & bake time.
## 0.1  = fast preview bake  (run this first to check layout)
## 0.06 = good quality / size balance  ← recommended for VINADI
## 0.03 = high quality (slow bake, large texture)
const TEXEL_SIZE         : float = 0.06  # maps to texel_scale in Godot 4.7

## Bake quality: 0=Low, 1=Medium, 2=High, 3=Ultra
## Use 0 for fast preview, 1 for final
const BAKE_QUALITY       : int   = 1

## Number of light bounces (indirect lighting passes)
const BOUNCES            : int   = 2

## Max lightmap atlas texture size (px). 4096 is standard; 8192 for large scenes.
const MAX_TEXTURE_SIZE   : int   = 4096

## Interior scene = no sky contribution to indirect light
const INTERIOR           : bool  = true
## ─────────────────────────────────────────────────────────────────────────────


func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[LightmapSetup] ERROR: No scene is open. Open world.scn first.")
		return

	print("")
	print("╔══════════════════════════════════════════════╗")
	print("║   VINADI — Lightmap Bake Setup               ║")
	print("╚══════════════════════════════════════════════╝")

	var lights_baked   : int = 0
	var lights_skipped : int = 0
	var meshes_baked   : int = 0
	var meshes_skipped : int = 0

	_walk(scene_root, lights_baked, lights_skipped, meshes_baked, meshes_skipped)

	# ── Add or configure LightmapGI ──────────────────────────────────────────
	var lmgi : LightmapGI = null
	for child in scene_root.get_children():
		if child is LightmapGI:
			lmgi = child
			break

	var lmgi_new := false
	if not lmgi:
		lmgi = LightmapGI.new()
		lmgi.name = "LightmapGI"
		scene_root.add_child(lmgi)
		lmgi.owner = scene_root
		lmgi_new = true

	lmgi.quality          = BAKE_QUALITY  as LightmapGI.BakeQuality
	lmgi.bounces          = BOUNCES
	lmgi.texel_scale      = TEXEL_SIZE
	lmgi.max_texture_size = MAX_TEXTURE_SIZE
	lmgi.use_denoiser     = true
	lmgi.interior         = INTERIOR
	lmgi.directional      = false   # saves memory; enable only if you need directional AO

	print("")
	print("── Results ─────────────────────────────────────")
	print("  Lights → BAKE_STATIC:    %d  (skipped already-static: %d)" % [lights_baked, lights_skipped])
	print("  Meshes → GI_MODE_STATIC: %d  (skipped already-static: %d)" % [meshes_baked, meshes_skipped])
	if lmgi_new:
		print("  LightmapGI:              ADDED to scene root")
	else:
		print("  LightmapGI:              found & updated")
	print("  Texel size:              %.3f m/px" % TEXEL_SIZE)
	print("  Quality:                 %s" % (["Low","Medium","High","Ultra"][BAKE_QUALITY]))
	print("  Bounces:                 %d" % BOUNCES)
	print("")
	print("── UV2 Note ─────────────────────────────────────")
	print("  Your scene uses embedded ArrayMesh sub-resources.")
	print("  Godot 4 auto-generates UV2 per-instance during bake.")
	print("  No manual UV2 unwrap needed — the baker handles it.")
	print("")
	print("── Next Steps ───────────────────────────────────")
	print("  1. Ctrl+S  → Save scene")
	print("  2. Scene → Lightmap Baking → Bake Lightmaps")
	print("     (Start with TEXEL_SIZE=0.1 / BAKE_QUALITY=0 for a fast preview)")
	print("  3. Ctrl+S  → Save again after bake completes")
	print("╔══════════════════════════════════════════════╗")
	print("║   Setup complete — ready to bake!            ║")
	print("╚══════════════════════════════════════════════╝")
	print("")


func _walk(node: Node, lights_baked: int, lights_skipped: int,
		meshes_baked: int, meshes_skipped: int) -> void:

	if node is Light3D:
		var light := node as Light3D
		if light.light_bake_mode != Light3D.BAKE_STATIC:
			light.light_bake_mode = Light3D.BAKE_STATIC
			light.shadow_enabled  = false   # shadows baked into lightmap texture
			lights_baked += 1
		else:
			lights_skipped += 1

	elif node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.gi_mode != GeometryInstance3D.GI_MODE_STATIC:
			mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
			meshes_baked += 1
		else:
			meshes_skipped += 1

	for child in node.get_children():
		_walk(child, lights_baked, lights_skipped, meshes_baked, meshes_skipped)
