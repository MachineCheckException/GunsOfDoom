extends SceneTree
const Document = preload("res://tools/forge/document.gd")
var failures := 0
var checks := 0

func _check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 12:
			printerr("FAIL forge document ", why)

func _edit() -> void:
	var doc := Document.new()
	var cell := Vector2i(12, 8)
	_check(doc.center(cell) == Vector3.ZERO and doc.tile(cell) == doc.FLOOR, "center")
	for y in doc.HEIGHT:
		for x in doc.WIDTH:
			var spot := Vector2i(x, y)
			_check(doc.coordinate(doc.center(spot)) == spot, "transform")
	_check(not doc.paint(Vector2i(-1, 0), doc.RED) and not doc.paint(cell, "X"), "invalid input")
	doc.begin()
	for x in 8:
		_check(doc.paint(Vector2i(x, 8), doc.WALL), "stroke")
	_check(doc.finish() and doc.dirty() and doc.locate(doc.WALL).size() == 8, "one stroke")
	_check(doc.undo() and not doc.undo() and not doc.dirty(), "undo")
	_check(doc.redo() and doc.locate(doc.WALL).size() == 8 and doc.undo(), "redo")
	_check(doc.paint(cell, doc.TARGET) and not doc.redo(), "branch")
	for i in 80:
		doc.paint(cell, doc.CRATE if i % 2 == 0 else doc.COVER)
	var depth := 0
	while doc.undo():
		depth += 1
	_check(depth == doc.LIMIT, "history bound")

func _format() -> void:
	var doc := Document.new()
	for name in doc.SAMPLES:
		_check(doc.example(name), "sample")
		_check(doc.locate(doc.RED).size() == doc.locate(doc.YELLOW).size(), "teams")
		_check(doc.locate(doc.TARGET).size() > 0, "targets")
		var before := doc.rows.duplicate()
		var encoded := JSON.stringify({"format": 1, "name": name, "rows": before})
		doc.clear()
		_check(doc.decode(encoded, name) == OK and before == doc.rows and not doc.dirty(), "decode")
	var bad_row := doc.rows.duplicate()
	bad_row[0] = "?".repeat(doc.WIDTH)
	var saved := doc.rows.duplicate()
	for data in ["", "false", "[]", "{}", "x".repeat(doc.FILE_LIMIT + 1),
			JSON.stringify({"format": 1, "name": "../x", "rows": saved}),
			JSON.stringify({"format": 1, "name": "x", "rows": bad_row}),
			JSON.stringify({"format": 2, "name": "x", "rows": saved}),
			JSON.stringify({"format": 1, "name": "x", "rows": saved.slice(1)}),
			JSON.stringify({"format": true, "name": "x", "rows": saved}),
			JSON.stringify({"format": 1, "name": "x", "rows": saved, "resource": "x"})]:
		_check(doc.decode(data) != OK and doc.rows == saved, "rejected corrupt input")
	for invalid in ["", ".", "..", "  ", "Парк ", "A\nB", "a/b", "a\\b", "user://x", "NUL", "a".repeat(29)]:
		_check(doc.save(invalid) == ERR_INVALID_PARAMETER and doc.read(invalid) == ERR_INVALID_PARAMETER, "name")

func _files() -> void:
	var doc := Document.new()
	var name := "Ёж-" + str(Time.get_ticks_usec())
	var filename := doc.path(name)
	if filename.is_empty() or FileAccess.file_exists(filename):
		_check(false, "temporary name")
		return
	doc.example(doc.SAMPLES.keys()[0])
	var before := doc.rows.duplicate()
	_check(doc.save(name) == OK and not doc.dirty() and name in doc.documents(), "save")
	doc.paint(Vector2i.ZERO, doc.TARGET)
	_check(doc.save(name) == ERR_ALREADY_EXISTS and doc.dirty(), "overwrite prompt")
	_check(doc.read(name) == OK and doc.rows == before, "disk roundtrip")
	doc.paint(Vector2i.ZERO, doc.CRATE)
	_check(doc.save(name, true) == OK, "replace")
	doc.clear()
	_check(doc.read(name) == OK and doc.tile(Vector2i.ZERO) == doc.CRATE, "new contents")
	_check(DirAccess.remove_absolute(filename) == OK, "cleanup")

func _initialize() -> void:
	_edit()
	_format()
	_files()
	_check(checks > 470, "incomplete run")
	print("FAIL " if failures else "PASS ", "forge document checks=", checks, " errors=", failures)
	quit(1 if failures else 0)
