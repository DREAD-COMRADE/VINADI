## ===========================================================================
## VINADI — Lightmap Bake Setup Tool
## Run this ONCE as an EditorScript before baking:
##   Script Editor → File → Open → tools/setup_lightmap.gd → File → Run
## ===========================================================================
@tool
extends EditorScript

const LIGHTMAP_TEXEL_SIZE    := 0.08  ## Smaller = higher resolution (0.04–0.1 is typical)
const LIGHTMAP_QUALITY       := 1     ## 0=Low, 1=Medium, 2=High, 3=Ultra
const LIGHTMAP_BOUNCES       := 2     ## Light bounces (2–4 for realistic indirect)
const LIGHTMAP_MAX_TEXTURE_SIZE := 4096

func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("No scene open. Open world.scn in the editor first.")
		return

	print("=== VINADI Lightmap Setup ===")
	var lights_set  := 0
	var meshes_set  := 0
	var csg_found   := 0

	# --- Walk entire tree ---
	_walk(scene_root, lights_set, meshes_set, csg_found)

	# --- Add LightmapGI if missing ---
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
		print("  [+] Added LightmapGI node to scene root")
	else:
		print("  [i] LightmapGI already exists")

	# Configure LightmapGI
	lmgi.quality            = LIGHTMAP_QUALITY as LightmapGI.BakeQuality
	lmgi.bounces            = LIGHTMAP_BOUNCES
	lmgi.texel_size         = LIGHTMAP_TEXEL_SIZE
	lmgi.max_texture_size   = LIGHTMAP_MAX_TEXTURE_SIZE
	lmgi.use_denoiser       = true
	lmgi.interior           = true  # No sky lighting (indoor level)
	lmgi.directional        = false # Saves memory; enable if you want directional AO

	print("")
	print("=== Setup Complete ===")
	print("  Lights set to STATIC:   %d" % lights_set)
	print("  Meshes set to STATIC:   %d" % meshes_set)
	print("  CSG nodes found:        %d  (WARNING: CSG cannot be lightmapped!)" % csg_found)
	print("")
	print("NEXT STEPS:")
	print("  1. Save the scene  (Ctrl+S)")
	print("  2. Go to:  Scene > Lightmap Baking > Bake Lightmaps")
	print("  3. Wait for bake to complete (may take several minutes)")
	print("  4. Save scene again after bake")
	if csg_found > 0:
		print("")
		push_warning("  !! %d CSGShape3D nodes found. CSG CANNOT receive or contribute to lightmaps." % csg_found)
		push_warning("     Convert them to MeshInstance3D via Mesh > Bake CSG Mesh in the editor.")


func _walk(node: Node, lights_set: int, meshes_set: int, csg_found: int) -> void:
	# --- Lights: set bake mode to STATIC ---
	if node is Light3D:
		(node as Light3D).light_bake_mode = Light3D.BAKE_STATIC
		lights_set += 1

	# --- MeshInstance3D: enable baked GI ---
	elif node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
		# Trigger UV2 generation flag (Godot generates UV2 at bake time automatically)
		meshes_set += 1

	# --- CSGShape3D: cannot be lightmapped, warn ---
	elif node.get_class().begins_with("CSG"):
		csg_found += 1

	for child in node.get_children():
		_walk(child, lights_set, meshes_set, csg_found)
