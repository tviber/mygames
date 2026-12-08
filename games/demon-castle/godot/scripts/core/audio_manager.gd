extends Node

signal theme_changed(track_id: String)

const MUSIC_BUS := "Music"
const SFX_BUS := "SFX"
const MUSIC_DIR := "res://assets/audio/music/"
const SFX_DIR := "res://assets/audio/sfx/"
const SILENT_DB := -80.0
const MUSIC_LEVEL_DB := 0.0
const DEFAULT_MASTER_VOLUME := 0.85
const DEFAULT_MUSIC_VOLUME := 0.72
const DEFAULT_SFX_VOLUME := 0.82
const DEFAULT_CROSSFADE := 0.7
const SFX_POOL_SIZE := 10

const TRACKS := {
	"title": {"file": "00-title.ogg", "loop": true},
	"battle": {"file": "01-battle.ogg", "loop": true},
	"boss": {"file": "02-boss.ogg", "loop": true},
	"victory": {"file": "03-victory.ogg", "loop": false},
	"battle_alt": {"file": "04-battle-alt.ogg", "loop": true},
	"gate": {"file": "10-gate.ogg", "loop": true},
	"time_gate": {"file": "11-time-gate.ogg", "loop": true},
	"sorrow": {"file": "12-sorrow.ogg", "loop": true},
	"clocktower": {"file": "13-clocktower.ogg", "loop": true},
	"catacomb": {"file": "14-catacomb.ogg", "loop": true},
	"safe": {"file": "15-sanctuary.ogg", "loop": true},
	"sanctuary": {"file": "15-sanctuary.ogg", "loop": true},
	"explore": {"file": "16-explore.ogg", "loop": true},
	"final_maze": {"file": "17-final-maze.ogg", "loop": true},
	"graveyard": {"file": "18-graveyard.ogg", "loop": true},
	"dracula": {"file": "19-dracula.ogg", "loop": true},
	"ending": {"file": "20-ending.ogg", "loop": true},
	"intro": {"file": "21-intro.ogg", "loop": true},
	"prologue": {"file": "21-intro.ogg", "loop": true},
}

const AREA_TRACKS := {
	"gate": "gate",
	"catacomb": "catacomb",
	"clocktower": "clocktower",
	"gallery": "explore",
	"library": "sorrow",
	"throne": "final_maze",
	"castle": "gate",
	"tower": "clocktower",
	"sanctuary": "safe",
	"courtyard": "graveyard",
	"graveyard": "graveyard",
	"arcane": "sorrow",
	"memory": "safe",
	"maze": "final_maze",
	"timegate": "time_gate",
}

const ROOM_TRACKS := {
	"clock-bell": "clocktower",
	"clock-sanctum": "clocktower",
	"gallery-sanctum": "explore",
	"library-observatory": "sorrow",
	"throne-hall": "final_maze",
}

const SFX := {
	"confirm": "confirm.ogg",
	"cancel": "cancel.wav",
	"cursor": "cursor.ogg",
	"hit": "hit.ogg",
	"critical": "critical.ogg",
	"guard": "guard.ogg",
	"heal": "heal.ogg",
	"pickup": "pickup.ogg",
	"door": "door.ogg",
	"encounter": "encounter.ogg",
	"save": "save.ogg",
	"defeat": "defeat.ogg",
	"flee": "flee.ogg",
}

const SFX_ALIASES := {
	"ui_accept": "confirm",
	"ui_cancel": "cancel",
	"ui_move": "cursor",
	"attack": "hit",
	"treasure": "pickup",
	"escape": "flee",
	"prayer": "save",
	"jingle_victory": "confirm",
	"jingle_defeat": "defeat",
}

var _music_players: Array[AudioStreamPlayer] = []
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cache: Dictionary = {}
var _active_music_index := -1
var _current_track_id := ""
var _current_track_loop := true
var _fade_tween: Tween
var _next_sfx_player := 0
var _music_paused := false
var _initialized := false
var _music_bus_index := -1
var _sfx_bus_index := -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_initialize()


func _initialize() -> void:
	if _initialized:
		return
	_initialized = true
	_ensure_buses()
	_create_players()
	_cache_sfx()
	refresh_settings()
	var state := get_node_or_null("/root/GameState")
	if state != null and state.has_signal("state_changed"):
		state.state_changed.connect(refresh_settings)


func _ensure_buses() -> void:
	var master_index := AudioServer.get_bus_index("Master")
	if master_index < 0:
		AudioServer.add_bus()
		master_index = AudioServer.bus_count - 1
		AudioServer.set_bus_name(master_index, "Master")
	_music_bus_index = _ensure_bus(MUSIC_BUS, master_index)
	_sfx_bus_index = _ensure_bus(SFX_BUS, master_index)


func _ensure_bus(bus_name: String, send_index: int) -> int:
	var index := AudioServer.get_bus_index(bus_name)
	if index >= 0:
		return index
	AudioServer.add_bus()
	index = AudioServer.bus_count - 1
	AudioServer.set_bus_name(index, bus_name)
	AudioServer.set_bus_send(index, AudioServer.get_bus_name(send_index))
	return index


func _create_players() -> void:
	for index in range(2):
		var player := AudioStreamPlayer.new()
		player.name = "MusicPlayer%d" % (index + 1)
		player.bus = MUSIC_BUS
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		player.finished.connect(_on_music_finished.bind(player))
		add_child(player)
		_music_players.append(player)
	for index in range(SFX_POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SfxPlayer%d" % (index + 1)
		player.bus = SFX_BUS
		player.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(player)
		_sfx_players.append(player)


func _cache_sfx() -> void:
	for sfx_name in SFX.keys():
		var path := SFX_DIR + str(SFX[sfx_name])
		if ResourceLoader.exists(path):
			var stream := load(path)
			if stream is AudioStream:
				_sfx_cache[sfx_name] = stream


func refresh_settings() -> void:
	_initialize()
	var state := get_node_or_null("/root/GameState")
	var settings: Dictionary = {}
	if state != null and state.get("settings") is Dictionary:
		settings = state.settings
	var master_volume := clampf(float(settings.get("master_volume", DEFAULT_MASTER_VOLUME)), 0.0, 1.0)
	var music_volume := clampf(float(settings.get("music_volume", DEFAULT_MUSIC_VOLUME)), 0.0, 1.0)
	var sfx_volume := clampf(float(settings.get("sfx_volume", DEFAULT_SFX_VOLUME)), 0.0, 1.0)
	settings["master_volume"] = master_volume
	settings["music_volume"] = music_volume
	settings["sfx_volume"] = sfx_volume
	var effective_music := music_volume if bool(settings.get("music", true)) else 0.0
	var effective_sfx := sfx_volume if bool(settings.get("sfx", true)) else 0.0
	_set_bus_volume("Master", master_volume)
	_set_bus_volume(MUSIC_BUS, effective_music)
	_set_bus_volume(SFX_BUS, effective_sfx)


func get_music_volume() -> float:
	var state := get_node_or_null("/root/GameState")
	if state != null and state.get("settings") is Dictionary:
		if not bool(state.settings.get("music", true)):
			return 0.0
		return clampf(float(state.settings.get("music_volume", DEFAULT_MUSIC_VOLUME)), 0.0, 1.0)
	return DEFAULT_MUSIC_VOLUME


func get_sfx_volume() -> float:
	var state := get_node_or_null("/root/GameState")
	if state != null and state.get("settings") is Dictionary:
		if not bool(state.settings.get("sfx", true)):
			return 0.0
		return clampf(float(state.settings.get("sfx_volume", DEFAULT_SFX_VOLUME)), 0.0, 1.0)
	return DEFAULT_SFX_VOLUME


func set_music_volume(linear_volume: float) -> void:
	_initialize()
	var clamped := clampf(linear_volume, 0.0, 1.0)
	var state := get_node_or_null("/root/GameState")
	if state != null and state.get("settings") is Dictionary:
		state.settings["music_volume"] = clamped
		state.settings["music"] = clamped > 0.001
	_set_bus_volume(MUSIC_BUS, clamped)


func set_sfx_volume(linear_volume: float) -> void:
	_initialize()
	var clamped := clampf(linear_volume, 0.0, 1.0)
	var state := get_node_or_null("/root/GameState")
	if state != null and state.get("settings") is Dictionary:
		state.settings["sfx_volume"] = clamped
		state.settings["sfx"] = clamped > 0.001
	_set_bus_volume(SFX_BUS, clamped)


func set_music_enabled(enabled: bool) -> void:
	var state := get_node_or_null("/root/GameState")
	var target := DEFAULT_MUSIC_VOLUME
	if state != null and state.get("settings") is Dictionary:
		state.settings["music"] = enabled
		target = clampf(float(state.settings.get("music_volume", DEFAULT_MUSIC_VOLUME)), 0.0, 1.0)
		if enabled and target <= 0.001:
			target = DEFAULT_MUSIC_VOLUME
			state.settings["music_volume"] = target
	_set_bus_volume(MUSIC_BUS, target if enabled else 0.0)


func set_sfx_enabled(enabled: bool) -> void:
	var state := get_node_or_null("/root/GameState")
	var target := DEFAULT_SFX_VOLUME
	if state != null and state.get("settings") is Dictionary:
		state.settings["sfx"] = enabled
		target = clampf(float(state.settings.get("sfx_volume", DEFAULT_SFX_VOLUME)), 0.0, 1.0)
		if enabled and target <= 0.001:
			target = DEFAULT_SFX_VOLUME
			state.settings["sfx_volume"] = target
	_set_bus_volume(SFX_BUS, target if enabled else 0.0)


func play_theme(theme: String, area_id: String = "", force_restart: bool = false) -> bool:
	_initialize()
	var track := _resolve_track(theme, area_id)
	if track.is_empty():
		return false
	var track_id := str(track.get("id", ""))
	var active_index := _active_music_index
	if (
		not force_restart
		and track_id == _current_track_id
		and active_index >= 0
		and active_index < _music_players.size()
		and _music_players[active_index].playing
	):
		return true
	var stream_path := MUSIC_DIR + str(track.get("file", ""))
	if not ResourceLoader.exists(stream_path):
		push_warning("AudioManager: missing music stream " + stream_path)
		return false
	var stream := load(stream_path) as AudioStream
	if stream == null:
		push_warning("AudioManager: could not load music stream " + stream_path)
		return false
	var loop := bool(track.get("loop", true))
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = loop

	var new_index := 0 if active_index != 0 else 1
	var new_player := _music_players[new_index]
	_current_track_id = track_id
	_current_track_loop = loop
	_active_music_index = new_index
	_music_paused = false
	new_player.stop()
	new_player.stream = stream
	new_player.bus = MUSIC_BUS
	new_player.volume_db = SILENT_DB
	new_player.stream_paused = false
	new_player.play()

	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.set_parallel(true)
	_fade_tween.set_trans(Tween.TRANS_SINE)
	_fade_tween.set_ease(Tween.EASE_IN_OUT)
	for index in _music_players.size():
		var player := _music_players[index]
		if not player.playing:
			continue
		var target := MUSIC_LEVEL_DB if index == new_index else SILENT_DB
		_fade_tween.tween_property(player, "volume_db", target, DEFAULT_CROSSFADE)
	_fade_tween.finished.connect(_finish_crossfade.bind(new_index))
	theme_changed.emit(track_id)
	return true


func play_room(room_data: Dictionary) -> bool:
	var area_id := str(room_data.get("area", ""))
	var room_id := str(room_data.get("id", ""))
	var explicit_track := str(room_data.get("music", ""))
	if not explicit_track.is_empty():
		return play_theme(explicit_track, area_id)
	if ROOM_TRACKS.has(room_id):
		return play_theme(str(ROOM_TRACKS[room_id]), area_id)
	if bool(room_data.get("safe", false)):
		return play_theme("safe", area_id)
	return play_theme("area", area_id)


func play_sfx(sfx_name: String, volume_db: float = 0.0, pitch_scale: float = 1.0) -> bool:
	_initialize()
	var resolved := sfx_name.strip_edges().to_lower()
	if SFX_ALIASES.has(resolved):
		resolved = str(SFX_ALIASES[resolved])
	if not SFX.has(resolved):
		return false
	var stream: AudioStream = _sfx_cache.get(resolved)
	if stream == null:
		var path := SFX_DIR + str(SFX[resolved])
		if not ResourceLoader.exists(path):
			return false
		var loaded := load(path) as AudioStream
		if loaded == null:
			return false
		stream = loaded
		_sfx_cache[resolved] = stream
	var player := _find_free_sfx_player()
	player.stop()
	player.stream = stream
	player.bus = SFX_BUS
	player.volume_db = volume_db
	player.pitch_scale = maxf(0.05, pitch_scale)
	player.play()
	return true


func stop_theme(fade_seconds: float = 0.5) -> void:
	_initialize()
	_current_track_id = ""
	_active_music_index = -1
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = create_tween()
	_fade_tween.set_parallel(true)
	_fade_tween.set_trans(Tween.TRANS_SINE)
	_fade_tween.set_ease(Tween.EASE_IN_OUT)
	for player in _music_players:
		if player.playing:
			_fade_tween.tween_property(player, "volume_db", SILENT_DB, fade_seconds)
	_fade_tween.chain().tween_callback(_stop_all_music)


func set_theme_paused(paused: bool = true) -> void:
	_initialize()
	_music_paused = paused
	for player in _music_players:
		player.stream_paused = paused


func is_theme_paused() -> bool:
	return _music_paused


func current_theme() -> String:
	return _current_track_id


func _resolve_track(theme: String, area_id: String) -> Dictionary:
	var theme_id := theme.strip_edges().to_lower()
	var area_key := area_id.strip_edges().to_lower()
	if theme_id == "area":
		theme_id = str(AREA_TRACKS.get(area_key, "explore"))
	elif theme_id.is_empty():
		theme_id = str(AREA_TRACKS.get(area_key, "explore"))
	if TRACKS.has(theme_id):
		var entry: Dictionary = TRACKS[theme_id].duplicate()
		entry["id"] = theme_id
		return entry
	if theme_id.ends_with(".ogg"):
		for candidate_id in TRACKS.keys():
			if str(TRACKS[candidate_id].get("file", "")) == theme_id:
				var entry: Dictionary = TRACKS[candidate_id].duplicate()
				entry["id"] = str(candidate_id)
				return entry
	return {}


func _finish_crossfade(new_index: int) -> void:
	if _active_music_index != new_index:
		return
	for index in _music_players.size():
		if index != new_index:
			_music_players[index].stop()


func _on_music_finished(player: AudioStreamPlayer) -> void:
	if _current_track_loop:
		return
	var index := _music_players.find(player)
	if index != _active_music_index:
		return
	_active_music_index = -1
	_current_track_id = ""


func _stop_all_music() -> void:
	for player in _music_players:
		player.stop()
		player.volume_db = SILENT_DB


func _find_free_sfx_player() -> AudioStreamPlayer:
	for offset in _sfx_players.size():
		var index := (_next_sfx_player + offset) % _sfx_players.size()
		if not _sfx_players[index].playing:
			_next_sfx_player = (index + 1) % _sfx_players.size()
			return _sfx_players[index]
	var fallback := _sfx_players[_next_sfx_player]
	_next_sfx_player = (_next_sfx_player + 1) % _sfx_players.size()
	return fallback


func _set_bus_volume(bus_name: String, linear_volume: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	var clamped := clampf(linear_volume, 0.0, 1.0)
	var muted := clamped <= 0.0001
	AudioServer.set_bus_mute(index, muted)
	var volume_db := SILENT_DB if muted else linear_to_db(clamped)
	AudioServer.set_bus_volume_db(index, volume_db)
