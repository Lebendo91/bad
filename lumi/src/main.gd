extends Node3D

func _ready() -> void:
	Log.info("main", "Lumi démarre — Godot %s" % Engine.get_version_info().string)
	Log.info("main", "SQLite disponible : %s" % ClassDB.class_exists("SQLite"))
	Log.info("main", "Horloge : %s (%s)" % [SimClock.clock_text(), SimClock.phase()])
