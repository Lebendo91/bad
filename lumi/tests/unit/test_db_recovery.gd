extends LumiTest
## Objectif M10 — sauvegarde robuste : sauvegardes VACUUM INTO et rotation, puis corruption
## volontaire (octets écrasés au milieu, en-tête détruit, dernière sauvegarde elle-même abîmée,
## aucune sauvegarde) : open() restaure la dernière sauvegarde valide et garde le fichier
## défectueux à part. Bases jetables sous user://lumi/test/, supprimées à la fin.

const JUNK := 0xA5
var dir := ""


func run() -> void:
	dir = "user://lumi/test/db_recovery_%d" % OS.get_process_id()
	_rm_rf(dir)
	_test_backup_and_rotation()
	_test_corrupt_middle()
	_test_destroyed_header()
	_test_latest_backup_also_corrupt()
	_test_no_backup()
	_test_manual_restore()
	_rm_rf(dir)
	check(not DirAccess.dir_exists_absolute(dir), "bases de test supprimées")
	check(checks >= 60, "toutes les vérifications ont été exécutées (%d)" % checks)


## Base remplie par MemoryStore (plusieurs centaines de pages), avec un repère « avant ».
func _make_store(sub: String) -> MemoryStore:
	var p := "%s/%s/lumi.db" % [dir, sub]
	var store := MemoryStore.new()
	check(store.open(p), "[%s] ouverture" % sub)
	for i in 1500:
		store.add_experience({"t": 1000.0 + i, "verb": ["pousser", "toucher", "lancer"][i % 3], "concept_id": i % 7,
			"appearance": [0.1 * (i % 10), 0.5, 0.25], "effects": [0.0, 1.0, 0.5, 0.125], "context": {"essai": i}})
	store.add_episode({"t_start": 5000.0, "summary": "souvenir d'avant la sauvegarde", "kind": "decouverte"})
	store.social_set("prenom", "Camille")
	store.flush()
	return store


func _count_experiences(store: MemoryStore) -> int:
	return int(store.db.query("SELECT COUNT(*) AS n FROM experiences;")[0]["n"])


func _page_size(p: String) -> int:
	var f := FileAccess.open(p, FileAccess.READ)
	var h := f.get_buffer(18)
	var ps := (h[16] << 8) | h[17]
	return 65536 if ps == 1 else ps


func _overwrite(p: String, offset: int, length: int, byte: int) -> void:
	var f := FileAccess.open(p, FileAccess.READ_WRITE)
	f.seek(offset)
	var junk := PackedByteArray()
	junk.resize(length)
	junk.fill(byte)
	f.store_buffer(junk)
	f.close()


func _byte_at(p: String, offset: int) -> int:
	var f := FileAccess.open(p, FileAccess.READ)
	f.seek(offset)
	return f.get_8()


func _test_backup_and_rotation() -> void:
	var store := _make_store("rotation")
	var db := store.db
	var b := db.backup("Test Été !")
	check(not b.is_empty() and FileAccess.file_exists(b), "sauvegarde créée par VACUUM INTO : %s" % b.get_file())
	check(b.begins_with(dir + "/rotation/backups/lumi_"), "sauvegarde rangée dans backups/ à côté de la base")
	check(db.list_backups().size() == 1 and db.list_backups()[0]["path"] == b, "sauvegarde listée")
	var copy := LumiDB.new()
	copy.backup_dir = dir + "/rotation/verif_backups"
	var c := FileAccess.open(b, FileAccess.READ)
	check(c.get_buffer(15).get_string_from_ascii() == "SQLite format 3", "la sauvegarde est une base SQLite")
	c = null
	# Rotation : faux fichiers datés (contenu sans importance), « maintenant » fixé à midi local.
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60.0
	var today := LumiDB._local_day(Time.get_unix_time_from_system())
	var now := today * 86400.0 + 12.0 * 3600.0 - bias
	DirAccess.remove_absolute(b)
	var made := {}
	for h in [0.1, 0.2, 0.3, 0.4, 0.5, 0.6]:
		made[_fake_backup(db, now - h * 3600.0)] = 0
	for k in range(1, 10):
		made[_fake_backup(db, now - k * 86400.0 - 0.5 * 3600.0)] = k   # la plus récente du jour k
		made[_fake_backup(db, now - k * 86400.0 - 2.0 * 3600.0)] = -k  # plus ancienne du même jour
	var other := dir + "/rotation/backups/autre_20261206-120000-000_test.db"
	FileAccess.open(other, FileAccess.WRITE).store_string("x")
	FileAccess.open(dir + "/rotation/backups/notes.txt", FileAccess.WRITE).store_string("x")
	var removed := db.rotate_backups(now)
	var kept := {}
	for it in db.list_backups():
		kept[it["path"]] = true
	var recent := db.list_backups().slice(0, 5)
	var expected := 0
	var ok := true
	for path in made:
		var k: int = made[path]
		var should_keep: bool = (k == 0 and path in recent.map(func(x): return x["path"])) or (k >= 1 and k <= 6)
		if path == _newest_of_today(made):
			should_keep = true
		if should_keep:
			expected += 1
		if kept.has(path) != should_keep:
			ok = false
			printerr("rotation inattendue pour %s (gardé=%s)" % [path.get_file(), kept.has(path)])
	check(ok and kept.size() == expected, "rotation : 5 récentes + la plus récente de chacun des 7 derniers jours (%d gardées)" % kept.size())
	check(removed == made.size() - expected, "rotation : %d anciennes sauvegardes supprimées" % removed)
	check(FileAccess.file_exists(other) and FileAccess.file_exists(dir + "/rotation/backups/notes.txt"), "rotation : fichiers étrangers intacts")
	store.close()


func _newest_of_today(made: Dictionary) -> String:
	var best := ""
	for p in made:
		if made[p] == 0 and (best.is_empty() or p > best):
			best = p
	return best


func _fake_backup(db: LumiDB, unix: float) -> String:
	DirAccess.make_dir_recursive_absolute(db.backup_dir)
	var p := db.backup_dir.path_join("lumi_%s_test.db" % LumiDB._stamp_utc_ms(unix))
	FileAccess.open(p, FileAccess.WRITE).store_string("faux")
	return p


func _test_corrupt_middle() -> void:
	var store := _make_store("milieu")
	var p := store.db.path
	var b := store.db.backup("test")
	store.add_episode({"t_start": 6000.0, "summary": "souvenir d'après la sauvegarde"})
	store.close()
	var size := FileAccess.open(p, FileAccess.READ).get_length()
	var ps := _page_size(p)
	var off := (size / ps / 2) * ps
	_overwrite(p, off, 2 * ps, JUNK)
	check(size > 20 * ps, "base de %d pages, deux pages écrasées au milieu (octet %d)" % [size / ps, off])
	var s2 := MemoryStore.new()
	check(s2.open(p), "ouverture malgré la corruption")
	check(s2.db.last_recovery == "restored" and s2.db.restored_from == b, "restauration automatique depuis la dernière sauvegarde")
	check(s2.db.integrity_ok(), "base restaurée intègre")
	check(not s2.episodes_with("avant la sauvegarde").is_empty() and s2.social_get("prenom") == "Camille", "données de la sauvegarde présentes")
	check(_count_experiences(s2) == 1500, "les 1500 expériences sauvegardées sont là")
	check(s2.episodes_with("après la sauvegarde").is_empty(), "données postérieures à la sauvegarde absentes (attendu)")
	var aside := s2.db.set_aside_path
	check(aside.contains(".corrompu-") and FileAccess.file_exists(aside), "fichier corrompu conservé à part : %s" % aside.get_file())
	check(FileAccess.open(aside, FileAccess.READ).get_length() == size and _byte_at(aside, off + 10) == JUNK, "le fichier mis de côté est bien l'original corrompu")
	s2.add_episode({"t_start": 7000.0, "summary": "la vie continue"})
	s2.close()
	var s3 := MemoryStore.new()
	check(s3.open(p) and s3.db.last_recovery == "" and not s3.episodes_with("la vie continue").is_empty(), "la base restaurée reste utilisable et persistante")
	s3.close()


func _test_destroyed_header() -> void:
	var store := _make_store("entete")
	var p := store.db.path
	var b := store.db.backup("test")
	store.close()
	_overwrite(p, 0, 100, 0)
	FileAccess.open(p + "-wal", FileAccess.WRITE).store_buffer(PackedByteArray([0x5A, 0x5A, 0x5A, 0x5A]))
	FileAccess.open(p + "-shm", FileAccess.WRITE).store_buffer(PackedByteArray([0x5B, 0x5B]))
	var s2 := MemoryStore.new()
	check(s2.open(p), "ouverture avec un en-tête détruit")
	check(s2.db.last_recovery == "restored" and s2.db.restored_from == b, "en-tête invalide détecté avant SQLite : sauvegarde restaurée")
	check(not s2.episodes_with("avant la sauvegarde").is_empty() and _count_experiences(s2) == 1500, "données de la sauvegarde présentes")
	var aside := s2.db.set_aside_path
	check(FileAccess.file_exists(aside) and _byte_at(aside, 0) == 0, "fichier à l'en-tête détruit conservé à part")
	check(FileAccess.file_exists(aside + "-wal") and _byte_at(aside + "-wal", 0) == 0x5A, "son -wal est mis de côté avec lui")
	check(FileAccess.file_exists(aside + "-shm") and _byte_at(aside + "-shm", 0) == 0x5B, "son -shm est mis de côté avec lui")
	check(not FileAccess.file_exists(p + "-wal") or FileAccess.open(p + "-wal", FileAccess.READ).get_length() == 0 or _byte_at(p + "-wal", 0) != 0x5A,
		"l'ancien -wal n'est pas rejoué sur la base restaurée")
	s2.close()


func _test_latest_backup_also_corrupt() -> void:
	var store := _make_store("deux")
	var p := store.db.path
	var b1 := store.db.backup("premiere")
	store.add_episode({"t_start": 6000.0, "summary": "entre les deux sauvegardes"})
	var b2 := store.db.backup("seconde")
	store.close()
	check(store.db.list_backups()[0]["path"] == b2, "la seconde sauvegarde est la plus récente")
	_overwrite(b2, 0, 100, 0x33)
	_overwrite(p, 0, 100, 0)
	var s2 := MemoryStore.new()
	check(s2.open(p) and s2.db.restored_from == b1, "dernière sauvegarde invalide : la précédente valide est utilisée")
	check(not s2.episodes_with("avant la sauvegarde").is_empty() and s2.episodes_with("entre les deux").is_empty(), "contenu de la sauvegarde précédente")
	check(FileAccess.file_exists(b2), "la sauvegarde invalide n'est pas supprimée")
	s2.close()


func _test_no_backup() -> void:
	var store := _make_store("sans")
	var p := store.db.path
	store.close()
	_overwrite(p, 0, 100, 0)
	var s2 := MemoryStore.new()
	check(s2.open(p), "corruption sans sauvegarde : la base s'ouvre quand même")
	check(s2.db.last_recovery == "reset" and s2.recent_episodes(5).is_empty(), "nouvelle base vide (rien d'inventé)")
	check(FileAccess.file_exists(s2.db.set_aside_path), "fichier corrompu conservé à part pour une récupération manuelle")
	check(s2.db.schema_version() == 1 and s2.db.integrity_ok(), "nouvelle base au schéma courant")
	s2.close()


func _test_manual_restore() -> void:
	var store := _make_store("manuelle")
	check(not store.db.restore_latest_backup(), "restauration manuelle sans sauvegarde : refus, base inchangée")
	check(store.is_open() and not store.episodes_with("avant la sauvegarde").is_empty(), "base toujours ouverte et intacte")
	store.db.backup("manuelle")
	store.add_episode({"t_start": 8000.0, "summary": "écrit après la sauvegarde"})
	check(store.db.restore_latest_backup(), "restauration manuelle depuis la dernière sauvegarde")
	check(store.is_open() and store.episodes_with("écrit après").is_empty() and not store.episodes_with("avant la sauvegarde").is_empty(),
		"base rouverte sur le contenu de la sauvegarde")
	check(FileAccess.file_exists(store.db.set_aside_path), "base remplacée conservée à part")
	store.close()


func _rm_rf(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for d in DirAccess.get_directories_at(path):
		_rm_rf(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
