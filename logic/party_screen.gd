extends Control
## One owner for focus, keyboard and visibility at each transition. The
## world keeps updating only when the live standings have been opened.
const Gate = preload("res://logic/party_gate.gd")
const Lobby = preload("res://logic/party_lobby.gd")
const Board = preload("res://logic/party_board.gd")
const Rules = preload("res://logic/party_rules.gd")

signal requested(nick: String)
signal action(what: String, args: Dictionary)
var gate := Gate.new()
var lobby := Lobby.new()
var board := Board.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gate.name = "Entry"
	lobby.name = "Lobby"
	board.name = "Standings"
	for panel in [gate, lobby, board]:
		panel.hide()
		add_child(panel)
	gate.requested.connect(requested.emit)
	gate.canceled.connect(_leave)
	board.action.connect(action.emit)
	lobby.action.connect(action.emit)

func _show_page(page: Control) -> void:
	gate.visible = page == gate
	board.visible = page == board
	lobby.visible = page == lobby

func entry(persist: bool, error := "") -> void:
	_show_page(gate)
	gate.begin(persist)
	if not error.is_empty():
		gate.entry(error)

func wait_for(message: String) -> void:
	_show_page(gate)
	gate.wait_for(message)

func show_room(state: Dictionary, playing: bool) -> void:
	match state.phase:
		Rules.LOBBY:
			_show_page(lobby)
			lobby.update_state(state)
		Rules.COUNTDOWN, Rules.LIVE:
			if playing:
				_show_page(board)
				board.update_state(state)
			else:
				_show_page(gate)
				gate.wait_for("", state)
		Rules.RESULTS:
			_show_page(board)
			board.update_state(state)

func notice(message: String) -> void:
	if lobby.visible:
		lobby.notice(message)
	elif board.visible:
		board.notice(message)

func handle(event: InputEvent) -> void:
	if gate.visible:
		gate.handle(event)
	elif lobby.visible:
		lobby.handle(event)
	elif board.visible:
		board.handle(event)

func _leave() -> void:
	action.emit("leave", {})

func back(live: bool) -> void:
	if board.visible and (board.bracket.close() or board.moments.back() or board.series.close()):
		return
	if live:
		action.emit("close", {})
	elif gate.visible:
		gate.back()
	elif lobby.visible and not lobby.close_overlay():
		_leave()
