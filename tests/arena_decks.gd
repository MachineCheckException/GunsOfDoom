extends SceneTree
## The Low preset drops exactly the top level, preserving every authored
## marking in the remaining mip chain, including on non-square boards.
const Layout = preload("res://logic/arena_layout.gd")
const RangeData = preload("res://logic/arena_range.gd")
var failures := 0
var count := 0
var disk := 0

func _check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL arena deck ", why)

func _compare(folder: String) -> void:
	var prefix := "res://art/%s/deck" % folder
	var path := prefix + "_low.res"
	var original: Texture2D = load(prefix + ".res")
	var compact: PortableCompressedTexture2D = load(path)
	_check(original != null and compact != null, folder + " missing resource")
	if not original or not compact:
		return
	var full := original.get_image()
	var low := compact.get_image()
	_check(not compact.keep_compressed_buffer, folder + " retained compressed copy")
	_check(low.get_size() * 2 == full.get_size(), folder + " dimensions")
	_check(low.get_mipmap_count() + 1 == full.get_mipmap_count(), folder + " mip levels")
	_check(low.get_format() == full.get_format(), folder + " image format")
	_check(low.get_data() == full.get_data().slice(full.get_mipmap_offset(1)), folder + " mip content")
	_check(low.get_data_size() * 4 <= full.get_data_size(), folder + " texture budget")
	disk += FileAccess.open(path, FileAccess.READ).get_length()
	print(folder, " mip bytes full/low ", full.get_data_size(), "/", low.get_data_size())
	count += 1

func _initialize() -> void:
	for id: int in Layout.DATA:
		# The Spillway uses the campaign's tiled surfaces at every quality.
		if Layout.original(id) and id != Layout.SPILLWAY:
			_compare(Layout.DATA[id].FOLDER)
	_compare(RangeData.FOLDER)
	print("FAIL " if failures else "PASS ", "arena decks=", count, " compressed bytes=", disk, " failures=", failures)
	quit(1 if failures else 0)
