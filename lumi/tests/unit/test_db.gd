extends LumiTest
## LumiDB : ouverture et pragmas, requêtes paramétrées, erreurs SQL sans plantage, transactions
## (rollback, transaction(callable), points de sauvegarde), migrations ordonnées, intégrité,
## sécurité des chemins. Base jetable sous user://lumi/test/, supprimée à la fin.

var dir := ""


func run() -> void:
	dir = "user://lumi/test/db_%d" % OS.get_process_id()
	_rm_rf(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	_test_open_and_pragmas()
	_test_queries_and_errors()
	_test_transactions()
	_test_migrations()
	_test_paths()
	_rm_rf(dir)
	check(not DirAccess.dir_exists_absolute(dir), "bases de test supprimées")
	# Une erreur de compilation d'une dépendance interrompt les fonctions sans faire échouer le
	# processus : on vérifie donc que toutes les vérifications ont bien été exécutées.
	check(checks >= 60, "toutes les vérifications ont été exécutées (%d)" % checks)


func _test_open_and_pragmas() -> void:
	var p := dir + "/base.db"
	var db := LumiDB.new()
	check(db.open(p), "ouverture d'une nouvelle base")
	check(db.is_open() and db.last_recovery == "", "base ouverte sans restauration")
	check(str(db.query("PRAGMA journal_mode;")[0]["journal_mode"]) == "wal", "journal en mode WAL")
	check(int(db.query("PRAGMA synchronous;")[0]["synchronous"]) == 1, "synchronous = NORMAL")
	check(int(db.query("PRAGMA foreign_keys;")[0]["foreign_keys"]) == 1, "clés étrangères actives")
	check(db.schema_version() == 0, "schéma vierge en version 0 (table meta créée)")
	check(db.integrity_ok() and db.last_integrity_report[0] == "ok", "contrôle d'intégrité ok")
	check(db.checkpoint(), "point de contrôle WAL")
	check(db.size_bytes() > 0, "taille de la base mesurée (%d octets)" % db.size_bytes())
	db.close()
	check(not db.is_open(), "fermeture")
	var f := FileAccess.open(p, FileAccess.READ)
	check(f != null and f.get_buffer(15).get_string_from_ascii() == "SQLite format 3", "en-tête SQLite sur le disque")
	f = null
	check(db.open(p) and db.schema_version() == 0, "réouverture")
	db.close()


func _test_queries_and_errors() -> void:
	var db := LumiDB.new()
	db.open(dir + "/requetes.db")
	check(db.exec("CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT NOT NULL, v REAL) STRICT;"), "création de table")
	check(db.exec("INSERT INTO t (name, v) VALUES (?, ?);", ["galet", 1.5]) and db.last_insert_rowid() == 1, "insertion paramétrée")
	var evil := "x'); DROP TABLE t; --"
	check(db.exec("INSERT INTO t (name, v) VALUES (?, ?);", [evil, null]), "texte hostile inséré comme donnée")
	var rows := db.query("SELECT id, name, v FROM t ORDER BY id;")
	check(rows.size() == 2 and rows[0]["name"] == "galet" and is_equal_approx(float(rows[0]["v"]), 1.5), "lecture des lignes")
	check(rows[1]["name"] == evil and rows[1]["v"] == null, "injection neutralisée, null relu")
	check(db.exec("UPDATE t SET v = ? WHERE id >= ?;", [2.0, 1]) and db.changes() == 2, "changes() après UPDATE")
	var errs := db.error_count
	check(not db.exec("SELEC n'importe quoi;"), "SQL invalide : échec signalé sans plantage")
	check(db.error_count == errs + 1 and not db.last_error.is_empty(), "erreur SQL comptée et décrite : %s" % db.last_error)
	check(not db.exec("INSERT INTO t (name) VALUES (NULL);"), "contrainte NOT NULL respectée")
	check(not db.exec("INSERT INTO t (name, v) VALUES (?, ?);", ["x", "pas un nombre"]), "table STRICT : type refusé")
	check(not db.exec("INSERT INTO t (name, v) VALUES (?, ?);", ["x", Vector3.ONE]), "paramètre Vector3 refusé (à encoder)")
	check(db.last_error.contains("Vector3"), "message explicite pour un paramètre non pris en charge")
	check(db.query("SELECT COUNT(*) AS n FROM t;")[0]["n"] == 2, "base toujours utilisable après les erreurs")
	db.close()
	check(not db.exec("SELECT 1;") and db.query("SELECT 1;").is_empty(), "requête sur base fermée : refus sans plantage")


func _count(db: LumiDB) -> int:
	return int(db.query("SELECT COUNT(*) AS n FROM t;")[0]["n"])


func _test_transactions() -> void:
	var db := LumiDB.new()
	db.open(dir + "/transactions.db")
	db.exec("CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE) STRICT;")
	check(db.begin() and db.in_transaction(), "begin()")
	db.exec("INSERT INTO t (name) VALUES ('a');")
	check(db.rollback() and not db.in_transaction() and _count(db) == 0, "rollback() annule l'insertion")
	db.begin()
	db.exec("INSERT INTO t (name) VALUES ('a');")
	check(db.commit() and _count(db) == 1, "commit() valide l'insertion")
	var ok := db.transaction(func() -> void:
		db.exec("INSERT INTO t (name) VALUES ('b');")
		db.exec("INSERT INTO t (name) VALUES ('a');"))  # doublon : viole UNIQUE
	check(not ok and _count(db) == 1, "transaction(callable) : erreur SQL -> tout est annulé")
	check(db.query("SELECT name FROM t WHERE name = 'b';").is_empty(), "la première insertion de la transaction a disparu")
	ok = db.transaction(func() -> bool:
		db.exec("INSERT INTO t (name) VALUES ('c');")
		return false)
	check(not ok and _count(db) == 1, "transaction(callable) renvoyant false -> annulée")
	ok = db.transaction(func() -> bool:
		return db.exec("INSERT INTO t (name) VALUES ('d');") and db.exec("INSERT INTO t (name) VALUES ('e');"))
	check(ok and _count(db) == 3 and not db.in_transaction(), "transaction(callable) réussie -> validée")
	db.begin()
	db.exec("INSERT INTO t (name) VALUES ('externe');")
	db.begin()
	db.exec("INSERT INTO t (name) VALUES ('interne');")
	check(db.rollback(), "rollback d'un niveau imbriqué (SAVEPOINT)")
	check(db.backup("pendant").is_empty(), "sauvegarde refusée pendant une transaction")
	check(db.commit(), "commit du niveau externe")
	check(not db.query("SELECT 1 FROM t WHERE name = 'externe';").is_empty() and db.query("SELECT 1 FROM t WHERE name = 'interne';").is_empty(),
		"imbrication : l'externe est gardé, l'interne annulé")
	check(not db.commit() and not db.rollback(), "commit/rollback sans transaction : refus")
	db.close()


func _test_migrations() -> void:
	var p := dir + "/migrations.db"
	var s1 := ["CREATE TABLE a (id INTEGER PRIMARY KEY, x TEXT) STRICT;", "INSERT INTO a (x) VALUES ('v1');"]
	var s2 := "ALTER TABLE a ADD COLUMN y INTEGER NOT NULL DEFAULT 7;"
	var bad := ["CREATE TABLE z (k INTEGER) STRICT;", "SELEC cassé;"]
	var db := LumiDB.new()
	db.open(p)
	check(db.migrate([s1]) and db.schema_version() == 1, "migration v1 appliquée")
	check(db.migrate([s1]) and db.schema_version() == 1 and db.query("SELECT COUNT(*) AS n FROM a;")[0]["n"] == 1, "migration déjà appliquée : rien n'est rejoué")
	check(db.migrate([s1, s2]) and db.schema_version() == 2, "migration v2 appliquée ensuite")
	check(int(db.query("SELECT y FROM a;")[0]["y"]) == 7, "les migrations s'appliquent dans l'ordre")
	var backups := db.list_backups()
	check(backups.size() == 1 and backups[0]["tag"] == "avant-migration-v2", "sauvegarde automatique avant de migrer une base existante")
	check(not db.migrate([s1, s2, bad]) and db.schema_version() == 2, "migration en échec : version inchangée")
	check(db.query("SELECT name FROM sqlite_master WHERE name = 'z';").is_empty(), "migration en échec : effets partiels annulés")
	var step3 := func(d: LumiDB) -> bool:
		return d.exec("CREATE TABLE b (k TEXT) STRICT;")
	check(db.migrate([s1, s2, step3]) and db.schema_version() == 3, "étape de migration sous forme de Callable")
	db.close()
	check(db.open(p) and db.schema_version() == 3, "version du schéma persistée")
	check(db.migrate([s1]) and db.schema_version() == 3, "base plus récente que le code : aucune migration")
	db.close()


func _test_paths() -> void:
	var db := LumiDB.new()
	for bad in ["user://autre.db", "user://lumi/../evil.db", "res://evil.db", "/tmp/evil.db", "user://lumi/:memory:",
			"user://lumi/test/a b.db", "user://lumi/./x.db", "user://lumi/", "file:user://lumi/x.db"]:
		check(not db.open(bad) and not db.is_open(), "chemin refusé : %s" % bad)
	check(not FileAccess.file_exists("user://autre.db") and not FileAccess.file_exists("user://evil.db"), "aucun fichier créé hors de user://lumi/")
	check(LumiDB.is_safe_path("user://lumi/lumi.db") and LumiDB.is_safe_path("user://lumi/backups/x_1.db"), "chemins valides acceptés")
	var db2 := LumiDB.new()
	db2.backup_dir = "user://ailleurs"
	check(not db2.open(dir + "/x.db"), "dossier de sauvegarde hors de user://lumi/ refusé")


func _rm_rf(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for d in DirAccess.get_directories_at(path):
		_rm_rf(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
