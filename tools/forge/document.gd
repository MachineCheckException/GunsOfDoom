extends RefCounted
## A small, fixed alphabet is the complete on-disk format. Documents never
## contain scene paths, resources, scripts or executable instructions.
const FORMAT := 1
const FOLDER := "user://arenas"
const WIDTH := 25
const HEIGHT := 17
const CELL := 2.0
const FLOOR := "."
const WALL := "#"
const CRATE := "C"
const COVER := "="
const TARGET := "T"
const RED := "R"
const YELLOW := "Y"
const TILES := [FLOOR, WALL, CRATE, COVER, TARGET, RED, YELLOW]
const LIMIT := 64
const FILE_LIMIT := 16384
const TITLE_LIMIT := 28
const SAMPLES := preload("res://tools/forge/examples.gd").PLANS
var title := "Эскиз"
var rows := PackedStringArray()
var _undo: Array[PackedStringArray] = []
var _redo: Array[PackedStringArray] = []
var _before := PackedStringArray()
var _saved := PackedStringArray()
var _saved_title := ""

func _init() -> void:
	clear()

static func inside(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < WIDTH and cell.y >= 0 and cell.y < HEIGHT

static func center(cell: Vector2i) -> Vector3:
	return Vector3(cell.x - WIDTH / 2, 0, cell.y - HEIGHT / 2) * CELL

static func coordinate(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / CELL + .5) + WIDTH / 2, floori(point.z / CELL + .5) + HEIGHT / 2)

static func title_ok(value: String) -> bool:
	if value.is_empty() or value.length() > TITLE_LIMIT or value != value.strip_edges():
		return false
	var letters := 0
	for c in value.to_lower():
		if c in " -_":
			continue
		if not (c in "0123456789" or "a" <= c and c <= "z" or "а" <= c and c <= "я" or c == "ё"):
			return false
		letters += 1
	var key := value.to_lower()
	if key in ["con", "aux", "prn", "nul"] or (key.length() == 4 and key.left(3) in ["com", "lpt"]
			and key[3] in "123456789"):
		return false
	return letters > 0

static func _valid(data: Variant) -> bool:
	if typeof(data) not in [TYPE_ARRAY, TYPE_PACKED_STRING_ARRAY] or data.size() != HEIGHT:
		return false
	for row in data:
		if typeof(row) != TYPE_STRING or row.length() != WIDTH:
			return false
		for c in row:
			if c not in TILES:
				return false
	return true

func _replace(name: String, data: PackedStringArray) -> void:
	title = name
	rows = data.duplicate()
	_saved_title = name
	_saved = rows.duplicate()
	_undo.clear()
	_redo.clear()
	_before.clear()

func clear() -> void:
	var blank := PackedStringArray()
	blank.resize(HEIGHT)
	blank.fill(FLOOR.repeat(WIDTH))
	_replace("Эскиз", blank)

func example(name: String) -> bool:
	if not SAMPLES.has(name) or not _valid(SAMPLES[name]):
		return false
	_replace(name, PackedStringArray(SAMPLES[name]))
	return true

func dirty() -> bool:
	return title != _saved_title or rows != _saved

func tile(cell: Vector2i) -> String:
	return rows[cell.y][cell.x] if inside(cell) else WALL

func locate(kind: String) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for y in HEIGHT:
		for x in WIDTH:
			if rows[y][x] == kind:
				found.append(Vector2i(x, y))
	return found

func begin() -> void:
	if _before.is_empty():
		_before = rows.duplicate()

func paint(cell: Vector2i, kind: String) -> bool:
	if not inside(cell) or kind not in TILES or tile(cell) == kind:
		return false
	var single := _before.is_empty()
	if single:
		begin()
	var line := rows[cell.y]
	rows[cell.y] = line.left(cell.x) + kind + line.substr(cell.x + 1)
	if single:
		finish()
	return true

func finish() -> bool:
	if _before.is_empty():
		return false
	var changed := rows != _before
	if changed:
		_undo.append(_before.duplicate())
		if _undo.size() > LIMIT:
			_undo.pop_front()
		_redo.clear()
	_before.clear()
	return changed

func undo() -> bool:
	finish()
	if _undo.is_empty():
		return false
	_redo.append(rows)
	rows = _undo.pop_back()
	return true

func redo() -> bool:
	finish()
	if _redo.is_empty():
		return false
	_undo.append(rows)
	rows = _redo.pop_back()
	return true

static func documents() -> PackedStringArray:
	var names := PackedStringArray()
	if DirAccess.dir_exists_absolute(FOLDER):
		for file in DirAccess.get_files_at(FOLDER):
			if file.ends_with(".json") and title_ok(file.get_basename()):
				names.append(file.get_basename())
	names.sort()
	return names

static func path(name: String) -> String:
	return FOLDER.path_join(name + ".json") if title_ok(name) else ""

func save(name: String, overwrite := false) -> Error:
	var filename := path(name)
	if filename.is_empty() or not _valid(rows):
		return ERR_INVALID_PARAMETER
	var err := DirAccess.make_dir_recursive_absolute(FOLDER)
	if err != OK:
		return err
	if not overwrite and FileAccess.file_exists(filename):
		return ERR_ALREADY_EXISTS
	var temporary := filename + ".%d.tmp" % Time.get_ticks_usec()
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if not file:
		return FileAccess.get_open_error()
	var text := JSON.stringify({"format": FORMAT, "name": name, "rows": rows}, "  ") + "\n"
	file.store_string(text)
	file.flush()
	err = file.get_error()
	file.close()
	if err == OK:
		err = DirAccess.rename_absolute(temporary, filename)
	if err != OK:
		DirAccess.remove_absolute(temporary)
		return err
	finish()
	title = name
	_saved_title = name
	_saved = rows.duplicate()
	return OK

func decode(text: String, expected := "") -> Error:
	if text.length() > FILE_LIMIT:
		return ERR_PARAMETER_RANGE_ERROR
	var parser := JSON.new()
	if parser.parse(text) != OK:
		return ERR_PARSE_ERROR
	var data: Variant = parser.data
	if not (data is Dictionary) or data.size() != 3 or typeof(data.get("format")) not in [TYPE_INT, TYPE_FLOAT] \
			or data.format != FORMAT \
			or not (data.get("name") is String) or not title_ok(data.name) or not _valid(data.get("rows")):
		return ERR_FILE_CORRUPT
	if not expected.is_empty() and expected != data.name:
		return ERR_FILE_CORRUPT
	_replace(data.name, PackedStringArray(data.rows))
	return OK

func read(name: String) -> Error:
	var filename := path(name)
	if filename.is_empty():
		return ERR_INVALID_PARAMETER
	var file := FileAccess.open(filename, FileAccess.READ)
	if not file:
		return FileAccess.get_open_error()
	if file.get_length() > FILE_LIMIT:
		return ERR_PARAMETER_RANGE_ERROR
	return decode(file.get_as_text(), name)
