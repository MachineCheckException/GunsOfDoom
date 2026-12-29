extends SceneTree
## Dedicated server entry. Run via Server.command or pass --bind and --port
## following Godot's "--" separator to override the local defaults.
const LanRoom = preload("res://logic/lan_room.gd")
const ArenaServer = preload("res://logic/arena_server.gd")
const USAGE := "Usage: Server.command [--bind IPv4] [--port UDP_PORT] [--first-score RED:YELLOW]"

func _initialize() -> void:
	_start.call_deferred()

func _start() -> void:
	var address := "192.168.0.31"
	var port := 31820
	var first_score: Array[int] = [0, 0]
	var args := OS.get_cmdline_user_args()
	for i in range(0, args.size(), 2):
		if i + 1 >= args.size() or args[i] not in ["--bind", "--port", "--first-score"]:
			printerr(USAGE)
			quit(2)
			return
		if args[i] == "--bind":
			address = args[i + 1]
		elif args[i] == "--first-score":
			var values := args[i + 1].split(":")
			if values.size() != 2:
				printerr(USAGE)
				quit(2)
				return
			for side in 2:
				var value := values[side]
				if not value.is_valid_int() or value.length() > 10 or value.to_int() < 0 or value.to_int() > 0xffffffff:
					printerr(USAGE)
					quit(2)
					return
				first_score[side] = value.to_int()
		else:
			port = args[i + 1].to_int() if args[i + 1].is_valid_int() else -1
	var stage := Node3D.new()
	stage.name = "DustRun"
	root.add_child(stage)
	var arena := ArenaServer.new()
	arena.name = "Arena"
	stage.add_child(arena)
	# TeamMatch clears these points when the last human leaves. A duel
	# never consumes the starting score of the first team round.
	arena.teams.scores.assign(first_score)
	var error := arena.listen(address, port)
	if error != OK:
		printerr("Cannot start Dust II at ", address, ":", port, ": ", error_string(error))
		quit(1)
		return
	var lobby := LanRoom.new()
	stage.add_child(lobby)
	if lobby.advertise(port, address) == OK:
		print("DUST SERVER LAN UDP ", LanRoom.PORT)
	else:
		push_warning("LAN discovery unavailable, clients can still use their last server")
	print("DUST SERVER VERSION ", ProjectSettings.get_setting("application/config/version"), " PROTOCOL ", ArenaServer.Wire.TEAM_REVISION, " DUEL ", ArenaServer.Wire.PACKED_REVISION, " FRIENDS ", ArenaServer.Packet.VERSION)
	print("DUST SERVER FIRST SCORE red=", arena.teams.scores[0], " yellow=", arena.teams.scores[1])
	print("DUST SERVER PID ", OS.get_process_id())
