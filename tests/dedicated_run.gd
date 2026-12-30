extends RefCounted
## Process coordination stays off ENet. A completed marker is always a rename
## from the same private run directory. Nothing is published to the LAN.
const Wire = preload("res://logic/net_wire.gd")
const ADDRESS := "127.0.0.1"
var folder := ""
var spec := {}
var worker := -1
var port := 0

func configure() -> bool:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].is_absolute_path():
		return false
	folder = args[0]
	worker = int(args[1]) if args.size() == 2 else -1
	spec = read("profile")
	port = int(spec.get("port", -1))
	return port >= 32960 and port < 32990 and Engine.physics_ticks_per_second == int(Wire.HZ) \
			and spec.has("workers") and worker < spec.workers.size()

func exists(key: String) -> bool:
	return FileAccess.file_exists(folder.path_join(key + ".json"))

func read(key: String) -> Dictionary:
	if not exists(key):
		return {}
	var value = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(key + ".json")))
	return value if value is Dictionary else {}

func write(key: String, data := {}) -> void:
	var path := folder.path_join(key + ".json")
	var stream := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	stream.store_string(JSON.stringify(data))
	stream.close()
	if DirAccess.rename_absolute(path + ".tmp", path) != OK:
		push_error("Cannot publish test marker ", key)

func complete(key: String) -> bool:
	for i in spec.workers.size():
		if not exists(key + str(i)):
			return false
	return true
