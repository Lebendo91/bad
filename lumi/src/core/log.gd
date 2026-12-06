extends Node
## Journal technique de l'application (autoload « Log »).
##
## Écrit dans user://lumi/logs/lumi.log avec rotation (3 fichiers de 1 Mo au plus).
## Ce journal sert au diagnostic ; ce n'est pas le journal de vie du personnage.

enum Level { DEBUG, INFO, WARN, ERROR }

const LOG_DIR := "user://lumi/logs"
const LOG_FILE := "user://lumi/logs/lumi.log"
const MAX_BYTES := 1_000_000
const KEEP_FILES := 3

var min_level: Level = Level.INFO
var echo_to_console := true
var _file: FileAccess
var _bytes_written := 0


func _enter_tree() -> void:
	DirAccess.make_dir_recursive_absolute(LOG_DIR)
	_rotate_if_needed()
	_file = FileAccess.open(LOG_FILE, FileAccess.READ_WRITE if FileAccess.file_exists(LOG_FILE) else FileAccess.WRITE)
	if _file:
		_file.seek_end()
		_bytes_written = _file.get_length()
	if OS.is_debug_build() and OS.has_feature("editor"):
		min_level = Level.DEBUG


func debug(tag: String, msg: String) -> void:
	_write(Level.DEBUG, tag, msg)


func info(tag: String, msg: String) -> void:
	_write(Level.INFO, tag, msg)


func warn(tag: String, msg: String) -> void:
	_write(Level.WARN, tag, msg)


func error(tag: String, msg: String) -> void:
	_write(Level.ERROR, tag, msg)


func _write(level: Level, tag: String, msg: String) -> void:
	if level < min_level:
		return
	var names := ["DEBUG", "INFO", "WARN", "ERROR"]
	var line := "%s [%s] %s: %s" % [Time.get_datetime_string_from_system(), names[level], tag, msg]
	if echo_to_console:
		if level >= Level.WARN:
			printerr(line)
		else:
			print(line)
	if _file:
		_file.store_line(line)
		_bytes_written += line.length() + 1
		if level >= Level.WARN:
			_file.flush()
		if _bytes_written > MAX_BYTES:
			_file.close()
			_rotate_if_needed(true)
			_file = FileAccess.open(LOG_FILE, FileAccess.WRITE)
			_bytes_written = 0


func _rotate_if_needed(force := false) -> void:
	if not FileAccess.file_exists(LOG_FILE):
		return
	var f := FileAccess.open(LOG_FILE, FileAccess.READ)
	var size := f.get_length() if f else 0
	if f:
		f.close()
	if not force and size < MAX_BYTES:
		return
	for i in range(KEEP_FILES - 1, 0, -1):
		var src := "%s.%d" % [LOG_FILE, i]
		var dst := "%s.%d" % [LOG_FILE, i + 1]
		if FileAccess.file_exists(src):
			DirAccess.rename_absolute(src, dst)
	DirAccess.rename_absolute(LOG_FILE, LOG_FILE + ".1")


func _exit_tree() -> void:
	if _file:
		_file.flush()
		_file.close()
