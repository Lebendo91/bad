extends LumiTest
## Fumée : autoloads présents, extension SQLite chargée, horloge cohérente.

func run() -> void:
	check(root.has_node("Log") and root.has_node("Config") and root.has_node("SimClock") and root.has_node("Events"), "autoloads présents")
	check(ClassDB.class_exists("SQLite"), "extension SQLite chargée")
	var clock = root.get_node("SimClock")
	check(clock.world_time > 1.0e9, "horloge initialisée sur l'heure locale")
	check(clock.daylight_at(13.0) > 0.99 and clock.daylight_at(1.0) < 0.01, "jour à 13 h, nuit à 1 h")
