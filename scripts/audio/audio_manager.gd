extends Node
## RE:CORE / Part 8: audio singleton (autoload "AudioManager").
##
## Owns two audio buses created at runtime:
##   Music - background music (BGM);
##   SFX   - sound effects.
## Master (index 0) is the built-in master bus. The linear volumes from
## SaveManager.settings ("master_volume", "music_volume", "sfx_volume", 0..1)
## are applied to Master / Music / SFX; every settings_changed signal re-applies
## them, so sliders in the menus take effect immediately and survive restarts
## (SaveManager persists settings).
##
## Music: [method play_bgm] cross-fades between two AudioStreamPlayers
## (TRANS_SINE, volume_db only - the bus volume is controlled separately).
## Calling play_bgm with the track that is already playing is a no-op, so
## DungeonManager can call it on every room change. stop_bgm() fades out.
## Scene transitions (SceneTransition autoload) call fade_out_bgm() before the
## fade-to-black and the new scene fades its track in, so music never cuts off
## abruptly. The generated WAV loops (tools/generate_audio_assets.py) are
## switched to LOOP_FORWARD at load time.
##
## Balance: the default SFX bus volume is a little quieter than music
## (SaveManager.DEFAULT_SETTINGS: music 0.80, sfx 0.70).
##
## Sound effects: [method play_sfx] plays a one-shot on a small round-robin
## pool of AudioStreamPlayers on the SFX bus, so several effects can overlap.
## Unknown names and missing files are reported once with print() and return
## false instead of crashing (the game stays playable without audio assets).
##
## Public API: play_bgm(track_name, fade_time = 0.8, force_restart = false),
## play_sfx(sfx_name), stop_bgm(fade_time = 0.5),
## fade_out_bgm(fade_time = 0.35), fade_in_bgm(track_name, fade_time = 0.4),
## apply_settings(),
## set_bus_volume(bus_name, linear), get_bus_volume(bus_name),
## get_current_bgm(), is_bgm_playing(), get_sfx_count(), get_last_sfx(),
## get_sfx_play_count(sfx_name), reset_counters().
## Signals: bgm_changed(track_name), bgm_stopped, sfx_played(sfx_name),
## volume_changed(bus_name, linear).
##
## The manager runs in PROCESS_MODE_ALWAYS: music keeps playing while the
## SceneTree is paused (pause / inventory / archive menus) and UI clicks work.

signal bgm_changed(track_name: String)
signal bgm_stopped
signal sfx_played(sfx_name: String)
signal volume_changed(bus_name: String, linear: float)

## BGM tracks: logical name -> WAV file. Every file is a seamless loop.
const TRACKS: Dictionary = {
	"menu": "res://assets/audio/music/menu_theme.wav",
	"base": "res://assets/audio/music/base_ambient.wav",
	"dungeon": "res://assets/audio/music/dungeon_tense.wav",
	"boss": "res://assets/audio/music/boss_epic.wav",
}
## Convenient aliases (file stems and a few synonyms -> logical track name).
const TRACK_ALIASES: Dictionary = {
	"menu_theme": "menu",
	"main_menu": "menu",
	"base_ambient": "base",
	"hub": "base",
	"dungeon_tense": "dungeon",
	"boss_epic": "boss",
}
## SFX: logical name -> WAV file.
const SFX: Dictionary = {
	"attack_swing": "res://assets/audio/sfx/attack_swing.wav",
	"enemy_hit": "res://assets/audio/sfx/enemy_hit.wav",
	"dodge": "res://assets/audio/sfx/dodge.wav",
	"player_hurt": "res://assets/audio/sfx/player_hurt.wav",
	"chest_open": "res://assets/audio/sfx/chest_open.wav",
	"loot_pickup": "res://assets/audio/sfx/loot_pickup.wav",
	"ability_activate": "res://assets/audio/sfx/ability_activate.wav",
	"ui_click": "res://assets/audio/sfx/ui_click.wav",
}
const BUS_MASTER: String = "Master"
const BUS_MUSIC: String = "Music"
const BUS_SFX: String = "SFX"
## Settings keys -> bus names.
const SETTING_BUSES: Dictionary = {
	"master_volume": BUS_MASTER,
	"music_volume": BUS_MUSIC,
	"sfx_volume": BUS_SFX,
}
## Volume (dB) treated as silence for fades.
const SILENT_DB: float = -60.0
## Default cross-fade duration when switching music (seconds).
const DEFAULT_FADE_TIME: float = 0.9
## Default fade-out duration of stop_bgm() (seconds).
const DEFAULT_STOP_FADE_TIME: float = 0.5
## Fade-out of the music during a scene fade-to-black (seconds): matches the
## SceneTransition fade time so the track is silent exactly at the cut.
const TRANSITION_FADE_OUT_TIME: float = 0.35
## Fade-in of the music when the next scene starts (seconds).
const TRANSITION_FADE_IN_TIME: float = 0.5
## Number of pooled one-shot SFX players.
const SFX_VOICE_COUNT: int = 10
## When true every play_sfx() call is also printed (debugging).
var verbose_sfx: bool = false

## Last successfully started BGM track ("" when nothing is playing).
var _current_bgm: String = ""
## Index (0/1) of the music player that currently owns the audible track.
var _active_music: int = 0
## Cached streams by path (null marks a missing file so it is reported once).
var _stream_cache: Dictionary = {}
## Missing paths already reported.
var _missing_reported: Dictionary = {}
## Linear volumes last applied, by bus name.
var _volumes: Dictionary = {BUS_MASTER: 1.0, BUS_MUSIC: 0.8, BUS_SFX: 0.7}

var _music_players: Array[AudioStreamPlayer] = []
var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_next: int = 0
var _bgm_tween: Tween = null
var _save_manager: Node = null
## Playback statistics (used by tests and the settings screen).
var _sfx_total: int = 0
var _sfx_last: String = ""
var _sfx_counts: Dictionary = {}
var _bgm_switch_count: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_buses()
	_create_players()
	_save_manager = get_node_or_null("/root/SaveManager")
	if _save_manager != null and _save_manager.has_signal("settings_changed"):
		if not _save_manager.settings_changed.is_connected(_on_setting_changed):
			_save_manager.settings_changed.connect(_on_setting_changed)
	apply_settings()


func _exit_tree() -> void:
	if _save_manager != null and _save_manager.has_signal("settings_changed") \
			and _save_manager.settings_changed.is_connected(_on_setting_changed):
		_save_manager.settings_changed.disconnect(_on_setting_changed)
	# Release players, tweens and cached streams cleanly on shutdown.
	_kill_bgm_tween()
	for player in _music_players:
		player.stop()
		player.stream = null
	stop_all_sfx()
	_stream_cache.clear()
	_current_bgm = ""
	# The audio thread releases stopped playbacks in real time; on a fast
	# shutdown (immediate quit, headless tests with --fixed-fps) give it a
	# short moment so Godot does not report leaked audio resources at exit.
	OS.delay_msec(150)


# --- Setup -------------------------------------------------------------------

## Creates the Music and SFX buses (idempotent: survives scene reloads and
## does nothing if the buses already exist in a project audio layout).
func _ensure_buses() -> void:
	for bus_name in [BUS_MUSIC, BUS_SFX]:
		if AudioServer.get_bus_index(bus_name) >= 0:
			continue
		var index: int = AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, bus_name)
		AudioServer.set_bus_send(index, BUS_MASTER)


func _create_players() -> void:
	if _music_players.is_empty():
		for index in range(2):
			var player := AudioStreamPlayer.new()
			player.name = "MusicPlayer%d" % index
			player.bus = BUS_MUSIC
			player.volume_db = SILENT_DB
			add_child(player)
			_music_players.append(player)
	if _sfx_players.is_empty():
		for index in range(SFX_VOICE_COUNT):
			var player := AudioStreamPlayer.new()
			player.name = "SfxPlayer%02d" % index
			player.bus = BUS_SFX
			player.volume_db = 0.0
			add_child(player)
			_sfx_players.append(player)


# --- Settings / volume --------------------------------------------------------

## Applies SaveManager.settings (or the defaults when SaveManager is absent)
## to the Master, Music and SFX buses. Works without a running game scene.
func apply_settings() -> void:
	var values: Dictionary = SaveManager.DEFAULT_SETTINGS.duplicate(true)
	var manager: Node = _save_manager if _save_manager != null else get_node_or_null("/root/SaveManager")
	if manager != null and manager.get("settings") != null:
		var current = manager.get("settings")
		if typeof(current) == TYPE_DICTIONARY:
			for key in current:
				values[key] = current[key]
	for key in SETTING_BUSES:
		set_bus_volume(String(SETTING_BUSES[key]), float(values.get(key, 1.0)))


func _on_setting_changed(key: String, _value: Variant) -> void:
	if not SETTING_BUSES.has(key):
		return
	var manager: Node = get_node_or_null("/root/SaveManager")
	var linear: float = 1.0
	if manager != null and typeof(manager.get("settings")) == TYPE_DICTIONARY:
		linear = float(manager.settings.get(key, 1.0))
	set_bus_volume(String(SETTING_BUSES[key]), linear)


## Sets a bus volume from a linear 0..1 value. 0 mutes the bus. Returns false
## for an unknown bus name.
func set_bus_volume(bus_name: String, linear: float) -> bool:
	var index: int = AudioServer.get_bus_index(bus_name)
	if index < 0:
		print("[AUDIO] Неизвестная аудиошина: %s." % bus_name)
		return false
	var value: float = clampf(linear, 0.0, 1.0)
	_volumes[bus_name] = value
	if value <= 0.0001:
		AudioServer.set_bus_mute(index, true)
		AudioServer.set_bus_volume_db(index, -80.0)
	else:
		AudioServer.set_bus_mute(index, false)
		AudioServer.set_bus_volume_db(index, linear_to_db(value))
	volume_changed.emit(bus_name, value)
	return true


## Last linear 0..1 volume applied to a bus.
func get_bus_volume(bus_name: String) -> float:
	if _volumes.has(bus_name):
		return float(_volumes[bus_name])
	return 0.0


# --- Music -------------------------------------------------------------------

## Normalises aliases and returns the logical track name, or "" if unknown.
func resolve_track_name(track_name: String) -> String:
	var key: String = track_name.strip_edges().to_lower()
	if TRACKS.has(key):
		return key
	if TRACK_ALIASES.has(key):
		return String(TRACK_ALIASES[key])
	return ""


## Cross-fades to the track. Returns false for an unknown name, a missing file
## or when this track is already playing (unless force_restart is true).
func play_bgm(track_name: String, fade_time: float = DEFAULT_FADE_TIME, force_restart: bool = false) -> bool:
	var key: String = resolve_track_name(track_name)
	if key.is_empty():
		print("[AUDIO] Неизвестный музыкальный трек: «%s»." % track_name)
		return false
	if key == _current_bgm and not force_restart and is_bgm_playing():
		return false
	var stream: AudioStream = _load_stream(String(TRACKS[key]), true)
	if stream == null:
		return false

	var outgoing: AudioStreamPlayer = _music_players[_active_music]
	_active_music = 1 - _active_music
	var incoming: AudioStreamPlayer = _music_players[_active_music]
	_kill_bgm_tween()
	incoming.stream = stream
	incoming.volume_db = SILENT_DB
	incoming.play()
	_current_bgm = key
	_bgm_switch_count += 1

	var duration: float = maxf(fade_time, 0.0)
	if duration <= 0.0:
		incoming.volume_db = 0.0
		outgoing.stop()
		outgoing.volume_db = SILENT_DB
	else:
		_bgm_tween = create_tween()
		_bgm_tween.set_parallel(true)
		_bgm_tween.tween_property(incoming, "volume_db", 0.0, duration) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_bgm_tween.tween_property(outgoing, "volume_db", SILENT_DB, duration) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_bgm_tween.chain().tween_callback(outgoing.stop)
	print("[AUDIO] Музыка: «%s» (%s)." % [key, String(TRACKS[key]).get_file()])
	bgm_changed.emit(key)
	return true


## Fades the current track out and stops it. Does nothing if nothing plays.
func stop_bgm(fade_time: float = DEFAULT_STOP_FADE_TIME) -> void:
	if _current_bgm.is_empty() and not is_bgm_playing():
		_current_bgm = ""
		return
	var active: AudioStreamPlayer = _music_players[_active_music]
	_kill_bgm_tween()
	var duration: float = maxf(fade_time, 0.0)
	if duration <= 0.0 or not active.playing:
		active.stop()
		active.volume_db = SILENT_DB
	else:
		_bgm_tween = create_tween()
		_bgm_tween.tween_property(active, "volume_db", SILENT_DB, duration) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_bgm_tween.tween_callback(active.stop)
	_current_bgm = ""
	print("[AUDIO] Музыка остановлена.")
	bgm_stopped.emit()


## Fades the current track out before a scene change (short, 0.35 s by
## default) so the transition has no abrupt audio cut. Safe to call when no
## music is playing.
func fade_out_bgm(fade_time: float = TRANSITION_FADE_OUT_TIME) -> void:
	stop_bgm(fade_time)


## Starts a track with a short fade-in (used by the scene entered after a
## fade-to-black). Same contract as [method play_bgm].
func fade_in_bgm(track_name: String, fade_time: float = TRANSITION_FADE_IN_TIME, force_restart: bool = false) -> bool:
	return play_bgm(track_name, fade_time, force_restart)


## Logical name of the current (or last requested) track, "" when stopped.
func get_current_bgm() -> String:
	return _current_bgm


## True while the active music player is producing sound.
func is_bgm_playing() -> bool:
	for player in _music_players:
		if player.playing:
			return true
	return false


## The music player that currently owns the audible track (tests / tools).
func get_active_music_player() -> AudioStreamPlayer:
	return _music_players[_active_music]


## Number of successful track switches since launch (tests / tools).
func get_bgm_switch_count() -> int:
	return _bgm_switch_count


func _kill_bgm_tween() -> void:
	if _bgm_tween != null and _bgm_tween.is_valid():
		_bgm_tween.kill()
	_bgm_tween = null


# --- Sound effects -------------------------------------------------------------

## Plays a one-shot sound effect on the SFX bus. Returns false for an unknown
## name or a missing file (reported once, no crash).
func play_sfx(sfx_name: String) -> bool:
	var key: String = sfx_name.strip_edges().to_lower()
	if not SFX.has(key):
		print("[AUDIO] Неизвестный звук: «%s»." % sfx_name)
		return false
	var stream: AudioStream = _load_stream(String(SFX[key]), false)
	if stream == null:
		return false
	if _sfx_players.is_empty():
		return false
	var player: AudioStreamPlayer = _sfx_players[_sfx_next]
	_sfx_next = (_sfx_next + 1) % _sfx_players.size()
	player.stream = stream
	player.volume_db = 0.0
	player.play()
	_sfx_total += 1
	_sfx_last = key
	_sfx_counts[key] = int(_sfx_counts.get(key, 0)) + 1
	if verbose_sfx:
		print("[AUDIO] SFX: %s." % key)
	sfx_played.emit(key)
	return true


## Stops every pooled SFX voice immediately (used on shutdown / in tests).
func stop_all_sfx() -> void:
	for player in _sfx_players:
		player.stop()
		player.stream = null


## Total number of successfully started sound effects.
func get_sfx_count() -> int:
	return _sfx_total


## Name of the most recent sound effect ("" before the first one).
func get_last_sfx() -> String:
	return _sfx_last


## How many times an effect has been started since launch / reset_counters().
func get_sfx_play_count(sfx_name: String) -> int:
	return int(_sfx_counts.get(sfx_name.to_lower(), 0))


## Clears SFX statistics and the BGM switch counter (tests / tools only).
func reset_counters() -> void:
	_sfx_total = 0
	_sfx_last = ""
	_sfx_counts.clear()
	_bgm_switch_count = 0


# --- Stream loading -------------------------------------------------------------

## Loads and caches an audio file. Music files are forced to seamless forward
## looping. Missing files are reported once with print() and return null.
func _load_stream(path: String, looping: bool) -> AudioStream:
	if _stream_cache.has(path):
		return _stream_cache[path] as AudioStream
	if not ResourceLoader.exists(path):
		_report_missing(path)
		_stream_cache[path] = null
		return null
	var stream: AudioStream = load(path) as AudioStream
	if stream == null:
		_report_missing(path)
		_stream_cache[path] = null
		return null
	if looping:
		_prepare_loop(stream)
	_stream_cache[path] = stream
	return stream


func _prepare_loop(stream: AudioStream) -> void:
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(round(wav.get_length() * float(wav.mix_rate)))
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true


func _report_missing(path: String) -> void:
	if _missing_reported.has(path):
		return
	_missing_reported[path] = true
	print("[AUDIO] Аудиофайл не найден: %s — звук отключён." % path)
