extends Node

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _cursor: int = 0


func _ready() -> void:
	for i in range(6):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)
	for sfx in ["swing", "hit", "parry", "break", "forge", "magic", "chest", "ui_click"]:
		var path := "res://assets/audio/%s.wav" % sfx
		if ResourceLoader.exists(path):
			_streams[sfx] = load(path)


func play_sfx(name: String, volume_db: float = -6.0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if not _streams.has(name):
		return
	var p := _players[_cursor]
	_cursor = (_cursor + 1) % _players.size()
	p.stream = _streams[name]
	p.volume_db = volume_db
	p.play()
