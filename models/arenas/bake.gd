extends SceneTree
## Offline asset cook. Run in the editor binary, never on a game server.
## The Blender source remains editable and is excluded from all exports.
const Geometry = preload("res://models/arenas/geometry.gd")
const SAVE := ResourceSaver.FLAG_COMPRESS
var name: String
var out: String
var scratch: String

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 1 and args[0] == "--compact":
		for folder: String in ["terminal", "factory", "roofs", "mall", "lab", "range"]:
			out = "res://art/%s/" % folder
			var deck: Texture2D = load(out + "deck.res")
			_compact(deck.get_image())
		quit()
		return
	assert(args.size() == 3, "expected: map prepare|finish scratch_directory")
	name = args[0]
	out = "res://art/%s/" % name
	scratch = args[2].path_join(name) + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out))
	DirAccess.make_dir_recursive_absolute(scratch)
	if args[1] == "prepare":
		_prepare()
	else:
		assert(args[1] == "finish")
		_finish()
	quit()

func _prepare() -> void:
	var src: GDScript = load("res://models/arenas/%s.gd" % name)
	var data: GDScript = load("res://logic/arena_%s.gd" % name)
	var pieces: Array = src.blocks()
	var map := Geometry.build(pieces, 0)
	var collision := PackedScene.new()
	assert(collision.pack(map) == OK)
	assert(ResourceSaver.save(collision, out + "structure.tscn") == OK)
	map.free()
	var b: Rect2 = data.BOUNDS
	var file := FileAccess.open(scratch + "plan.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"name": name, "bounds": [
		b.position.x / 40.0, b.position.y / 40.0, b.end.x / 40.0, b.end.y / 40.0
	], "pieces": pieces}, "  "))
	print(name, " physical boxes=", pieces.size())

func _image(label: String, mipmaps: bool) -> void:
	var im := Image.load_from_file(scratch + label + ".png")
	assert(im != null and not im.is_empty())
	if mipmaps:
		im.generate_mipmaps()
	var tex := ImageTexture.create_from_image(im)
	assert(ResourceSaver.save(tex, out + label + ".res", SAVE) == OK)
	if label == "deck":
		_compact(im)

func _compact(im: Image) -> void:
	# Strip the largest mip before export. Low can upload the exact remaining
	# chain without decoding, resizing or allocating the full texture first.
	assert(im.get_mipmap_count() >= 2)
	var pixels := im.get_data().slice(im.get_mipmap_offset(1))
	var smaller := Image.create_from_data(im.get_width() >> 1, im.get_height() >> 1,
			true, im.get_format(), pixels)
	var tex := PortableCompressedTexture2D.new()
	# Retain the encoded form just while writing it in this offline tool.
	# The saved per-texture flag stays false, freeing the buffer on clients.
	var previous := PortableCompressedTexture2D.is_keeping_all_compressed_buffers()
	PortableCompressedTexture2D.set_keep_all_compressed_buffers(true)
	tex.create_from_image(smaller, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
	var result := ResourceSaver.save(tex, out + "deck_low.res", SAVE)
	PortableCompressedTexture2D.set_keep_all_compressed_buffers(previous)
	assert(result == OK, "Could not write " + out + "deck_low.res")
	print(out, " Low ", smaller.get_size(), " bytes ", smaller.get_data_size())

func _finish() -> void:
	_image("overview", false)
	_image("deck", true)
	_image("wear", true)
	var mesh := ArrayMesh.new()
	var file := FileAccess.open(scratch + "surfaces.bin", FileAccess.READ)
	assert(file.get_buffer(4).get_string_from_ascii() == "DRM1")
	for kind: String in ["enamel", "deck"]:
		var size := file.get_32()
		var triangles := file.get_32()
		assert(size > 0 and size < 800000 and triangles > 0 and triangles < 200000)
		var pos := PackedVector3Array()
		var color := PackedColorArray()
		var uv := PackedVector2Array()
		pos.resize(size)
		color.resize(size)
		uv.resize(size)
		for i in size:
			pos[i] = Vector3(file.get_float(), file.get_float(), file.get_float())
			uv[i] = Vector2(file.get_float(), file.get_float())
			color[i] = Color8(file.get_8(), file.get_8(), file.get_8())
		var indices := file.get_buffer(triangles * 12).to_int32_array()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pos
		arrays[Mesh.ARRAY_COLOR] = color
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
		# The arena scene supplies the deck per client and per quality
		# level. A dependency here would pull both textures into Low.
		if kind == "enamel":
			material.albedo_texture = load(out + "wear.res")
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var mpath := out + kind + ".tres"
		assert(ResourceSaver.save(material, mpath) == OK)
		mesh.surface_set_material(mesh.get_surface_count() - 1, load(mpath))
		print(name, " ", kind, " vertices=", size, " triangles=", triangles)
	assert(file.get_position() == file.get_length(), "unexpected trailing data")
	assert(ResourceSaver.save(mesh, out + "geometry.res", SAVE) == OK)
