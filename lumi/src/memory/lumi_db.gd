class_name LumiDB
extends RefCounted
## Enveloppe SQLite de Lumi (extension godot-sqlite).
##
## - Un fichier de base sous user://lumi/ : tout chemin lu ou écrit est vérifié, le reste est refusé.
## - Mode WAL, synchronous=NORMAL, clés étrangères actives, délai d'attente sur verrou.
## - Schéma versionné : table meta (clé « schema_version ») et migrations ordonnées (migrate()).
## - Transactions imbriquables (SAVEPOINT) et transaction(callable) tout-ou-rien.
## - Contrôle d'intégrité, sauvegardes tournantes par VACUUM INTO dans backups/,
##   restauration automatique à l'ouverture si l'en-tête ou l'intégrité sont invalides.
## - Les erreurs SQL sont journalisées et renvoyées (false / tableau vide), sans plantage.
##
## Non thread-safe : n'utiliser qu'un seul fil (le fil principal).
## Les autoloads (Log) sont résolus à l'exécution : ce script ne doit pas les nommer en dur,
## car il peut être compilé avant leur enregistrement (scripts lancés par « godot -s »).

const ROOT_DIR := "user://lumi"
const DEFAULT_PATH := "user://lumi/lumi.db"
## Sauvegardes conservées : les plus récentes, plus une par jour sur les derniers jours.
const KEEP_RECENT_BACKUPS := 5
const KEEP_DAILY_DAYS := 7
## Taille maximale du fichier WAL après un point de contrôle (octets).
const WAL_SIZE_LIMIT := 8 * 1024 * 1024
const _LOG_TAG := "base"
## Les 16 premiers octets de tout fichier SQLite 3 : « SQLite format 3 » suivi d'un octet nul.
const _MAGIC := [83, 81, 76, 105, 116, 101, 32, 102, 111, 114, 109, 97, 116, 32, 51, 0]

## Chemin (user://lumi/…) de la base ouverte ou à ouvrir.
var path := ""
## Dossier des sauvegardes. Vide = « backups/ » à côté de la base (user://lumi/backups pour la
## base principale). Doit rester sous user://lumi/.
var backup_dir := ""
## Contrôle d'intégrité complet à l'ouverture (recommandé ; quelques ms pour quelques Mo).
var check_integrity_on_open := true
## Sauvegarde automatique avant d'appliquer une migration à une base existante.
var backup_before_migration := true

## Dernier message d'erreur SQL (ou de fichier).
var last_error := ""
## Nombre d'erreurs SQL depuis la création de l'objet.
var error_count := 0
## Rapport du dernier contrôle d'intégrité (« ok » si tout va bien).
var last_integrity_report := PackedStringArray()
## Bilan de la dernière ouverture : "" (normale), "restored" (sauvegarde restaurée) ou
## "reset" (aucune sauvegarde valide : nouvelle base vide).
var last_recovery := ""
## Sauvegarde utilisée lors de la dernière restauration ("" sinon).
var restored_from := ""
## Fichier défectueux mis de côté lors de la dernière restauration ("" sinon).
var set_aside_path := ""

var _db = null  # instance SQLite (non typée : l'extension peut manquer)
var _tx_depth := 0
var _tx_failed: Array[bool] = []

static var _safe_re: RegEx
static var _warned_once := {}


# ---------------------------------------------------------------------------
# Ouverture et fermeture
# ---------------------------------------------------------------------------

## Ouvre (ou crée) la base. Vérifie d'abord l'en-tête du fichier ; si l'en-tête, l'ouverture ou
## le contrôle d'intégrité échouent, restaure automatiquement la sauvegarde valide la plus récente
## (le fichier défectueux est conservé à part). Renvoie false seulement si aucune base utilisable
## n'a pu être obtenue (extension absente, chemin refusé, disque inaccessible…).
func open(p_path: String = DEFAULT_PATH) -> bool:
	if is_open():
		close()
	last_recovery = ""
	restored_from = ""
	set_aside_path = ""
	if not ClassDB.class_exists("SQLite"):
		return _refuse("extension godot-sqlite absente : base indisponible")
	if not is_safe_path(p_path):
		return _refuse("chemin de base refusé (doit rester sous %s/) : %s" % [ROOT_DIR, p_path])
	path = p_path
	if backup_dir.is_empty():
		backup_dir = path.get_base_dir().path_join("backups")
	if not is_safe_path(backup_dir):
		return _refuse("dossier de sauvegarde refusé (doit rester sous %s/) : %s" % [ROOT_DIR, backup_dir])
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())

	var problem := _file_problem(path)
	if not problem.is_empty() and not _recover(problem):
		return false
	if not _open_and_configure():
		if not _recover("ouverture impossible : %s" % last_error) or not _open_and_configure():
			return _refuse("impossible d'ouvrir la base %s" % path)
	if check_integrity_on_open and not integrity_ok():
		var report := "; ".join(last_integrity_report)
		_close_raw()
		if not _recover("contrôle d'intégrité en échec : %s" % report.left(300)) or not _open_and_configure():
			return _refuse("impossible d'ouvrir la base restaurée %s" % path)
		if not integrity_ok():
			_close_raw()
			return _refuse("la base restaurée est elle aussi invalide : %s" % "; ".join(last_integrity_report))
	if not _bootstrap_meta():
		_close_raw()
		return _refuse("création de la table meta impossible : %s" % last_error)
	return true


func is_open() -> bool:
	return _db != null


## Fermeture propre : annule une transaction restée ouverte, point de contrôle WAL, optimisation.
func close() -> void:
	if _db == null:
		return
	if _tx_depth > 0:
		_log("warn", "transaction encore ouverte à la fermeture : annulée")
		_db.query("ROLLBACK;")
		_tx_depth = 0
		_tx_failed.clear()
	checkpoint()
	exec("PRAGMA optimize;")
	_close_raw()


func _notification(what: int) -> void:
	# Filet de sécurité : un objet libéré sans close() ferme quand même la connexion.
	if what == NOTIFICATION_PREDELETE and _db != null:
		_db.close_db()
		_db = null


# ---------------------------------------------------------------------------
# Requêtes
# ---------------------------------------------------------------------------

## Exécute une ou plusieurs instructions SQL. Les paramètres « ? » acceptent null, bool, int,
## float, String, StringName et PackedByteArray (le reste doit être encodé, en JSON par exemple).
## Renvoie false en cas d'erreur (journalisée, last_error renseigné).
func exec(sql: String, params: Array = []) -> bool:
	if _db == null:
		_fail("base fermée", sql)
		return false
	var bad := _param_problem(params)
	if not bad.is_empty():
		_fail(bad, sql)
		return false
	var ok: bool = _db.query(sql) if params.is_empty() else _db.query_with_bindings(sql, params)
	if not ok:
		_fail(str(_db.error_message), sql)
	return ok


## Exécute une requête et renvoie ses lignes (tableau vide en cas d'erreur).
func query(sql: String, params: Array = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if exec(sql, params):
		out.assign(_db.query_result_by_reference)
	return out


## Identifiant de la dernière ligne insérée par cette connexion.
func last_insert_rowid() -> int:
	return int(_db.last_insert_rowid) if _db != null else 0


## Nombre de lignes modifiées par la dernière instruction INSERT/UPDATE/DELETE.
func changes() -> int:
	var rows := query("SELECT changes() AS n;")
	return int(rows[0]["n"]) if not rows.is_empty() else 0


# ---------------------------------------------------------------------------
# Transactions
# ---------------------------------------------------------------------------

## Démarre une transaction (BEGIN IMMEDIATE), ou un point de sauvegarde si une transaction est
## déjà ouverte. À utiliser à la place d'un « BEGIN » écrit à la main.
func begin() -> bool:
	if _db == null:
		_fail("base fermée", "BEGIN")
		return false
	var ok := exec("BEGIN IMMEDIATE;") if _tx_depth == 0 else exec("SAVEPOINT lumi_sp_%d;" % _tx_depth)
	if ok:
		_tx_depth += 1
		_tx_failed.push_back(false)
	return ok


## Valide le niveau de transaction courant. En cas d'échec, ce niveau est annulé.
func commit() -> bool:
	if _tx_depth == 0:
		_log("warn", "commit() sans transaction ouverte")
		return false
	if _transaction_lost():
		return false
	var ok := exec("COMMIT;") if _tx_depth == 1 else exec("RELEASE lumi_sp_%d;" % (_tx_depth - 1))
	if ok:
		_tx_depth -= 1
		_tx_failed.pop_back()
	else:
		rollback()
	return ok


## Annule le niveau de transaction courant (ROLLBACK, ou ROLLBACK TO pour un niveau imbriqué).
func rollback() -> bool:
	if _tx_depth == 0:
		return false
	if _transaction_lost():
		return true
	var ok: bool
	if _tx_depth == 1:
		ok = exec("ROLLBACK;")
	else:
		var sp := "lumi_sp_%d" % (_tx_depth - 1)
		ok = exec("ROLLBACK TO %s;" % sp)
		ok = exec("RELEASE %s;" % sp) and ok
	_tx_depth -= 1
	_tx_failed.pop_back()
	if _tx_depth > 0 and not ok:
		_tx_failed[_tx_depth - 1] = true
	return ok


func in_transaction() -> bool:
	return _tx_depth > 0


## Exécute fn (synchrone, sans await) dans une transaction. Valide si fn ne renvoie pas false
## et si aucune erreur SQL n'est survenue pendant son exécution ; sinon tout est annulé.
## Renvoie true si la transaction a été validée.
func transaction(fn: Callable) -> bool:
	if not begin():
		return false
	var level := _tx_depth
	var result: Variant = fn.call()
	if _tx_depth != level:
		_log("error", "transaction() : begin/commit déséquilibrés dans la fonction appelée")
		while _tx_depth >= level:
			rollback()
		return false
	var failed := _tx_failed[_tx_depth - 1] or (result is bool and result == false)
	if failed:
		rollback()
		return false
	return commit()


## SQLite peut avoir annulé la transaction de lui-même (disque plein, E/S…) : on resynchronise.
func _transaction_lost() -> bool:
	if _db != null and int(_db.get_autocommit()) != 0:
		_log("warn", "transaction annulée par SQLite (erreur grave) : état resynchronisé")
		_tx_depth = 0
		_tx_failed.clear()
		return true
	return false


# ---------------------------------------------------------------------------
# Schéma et migrations
# ---------------------------------------------------------------------------

## Version du schéma enregistrée dans meta (0 = base vierge).
func schema_version() -> int:
	var rows := query("SELECT value FROM meta WHERE key = 'schema_version';")
	return int(str(rows[0]["value"])) if not rows.is_empty() else 0


## Applique les migrations manquantes, dans l'ordre. steps[i] fait passer le schéma de la
## version i à i + 1 ; chaque étape est une String SQL, un tableau d'instructions SQL, ou un
## Callable(db: LumiDB) -> bool. Chaque étape est atomique (transaction avec la mise à jour de
## schema_version). Les migrations appliquées sont immuables : on n'en ajoute qu'à la fin.
## Retour arrière : une sauvegarde « avant-migration » est prise avant de modifier une base
## existante (les migrations ne sont pas réversibles autrement).
func migrate(steps: Array) -> bool:
	if _db == null:
		_fail("base fermée", "migrate")
		return false
	var current := schema_version()
	var target := steps.size()
	if current > target:
		_log("warn", "schéma v%d plus récent que celui de cette version (v%d) : aucune migration" % [current, target])
		return true
	if current == target:
		return true
	if current > 0 and backup_before_migration:
		if backup("avant-migration-v%d" % (current + 1)).is_empty():
			_log("warn", "sauvegarde préalable à la migration impossible ; migration tentée quand même")
	for i in range(current, target):
		var ok := begin()
		if ok:
			ok = _apply_step(steps[i])
			ok = ok and exec("UPDATE meta SET value = ? WHERE key = 'schema_version';", [str(i + 1)])
			ok = commit() if ok else (rollback() and false)
		if not ok:
			_log("error", "migration v%d en échec (%s) : schéma laissé en v%d" % [i + 1, last_error, i])
			return false
		_log("info", "schéma migré en v%d" % (i + 1))
	return true


func _apply_step(step: Variant) -> bool:
	if step is String:
		return exec(step)
	if step is Array or step is PackedStringArray:
		for sql in step:
			if not exec(str(sql)):
				return false
		return true
	if step is Callable:
		var r: Variant = (step as Callable).call(self)
		return r is bool and r and not _tx_failed[_tx_depth - 1]
	_fail("étape de migration de type %s non prise en charge" % type_string(typeof(step)), "migrate")
	return false


func _bootstrap_meta() -> bool:
	return exec("CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY NOT NULL, value TEXT) STRICT;") \
		and exec("INSERT OR IGNORE INTO meta (key, value) VALUES ('schema_version', '0');")


# ---------------------------------------------------------------------------
# Intégrité, WAL, taille
# ---------------------------------------------------------------------------

## PRAGMA integrity_check : true si la base est saine. Détail dans last_integrity_report.
func integrity_ok() -> bool:
	last_integrity_report = PackedStringArray()
	if _db == null:
		last_integrity_report.append("base fermée")
		return false
	var ok: bool = _db.query("PRAGMA integrity_check(20);")
	for row in _db.query_result_by_reference:
		for k in row:
			last_integrity_report.append(str(row[k]))
	if not ok:
		last_integrity_report.append(str(_db.error_message))
	return ok and last_integrity_report.size() == 1 and last_integrity_report[0] == "ok"


## Point de contrôle WAL complet (le contenu du journal est recopié dans la base, journal tronqué).
func checkpoint() -> bool:
	var rows := query("PRAGMA wal_checkpoint(TRUNCATE);")
	return not rows.is_empty() and int(rows[0].get("busy", 1)) == 0


## Place occupée sur le disque (fichier principal + journal WAL), en octets.
func size_bytes() -> int:
	var total := 0
	for suffix in ["", "-wal"]:
		total += maxi(0, _file_size(path + suffix))
	return total


# ---------------------------------------------------------------------------
# Sauvegardes
# ---------------------------------------------------------------------------

## Copie cohérente de la base (VACUUM INTO) dans backup_dir, nommée
## <base>_<AAAAMMJJ-HHMMSS-mmm UTC>_<tag>.db, puis rotation (5 récentes + 1 par jour sur 7 jours).
## Renvoie le chemin de la sauvegarde, ou "" en cas d'échec (impossible pendant une transaction).
func backup(tag: String = "auto") -> String:
	if _db == null:
		_log("warn", "sauvegarde impossible : base fermée")
		return ""
	if _tx_depth > 0:
		_log("warn", "sauvegarde impossible pendant une transaction")
		return ""
	DirAccess.make_dir_recursive_absolute(backup_dir)
	var now := Time.get_unix_time_from_system()
	var base := "%s_%s" % [_stem(), _stamp_utc_ms(now)]
	var clean := _clean_tag(tag)
	var target := backup_dir.path_join("%s_%s.db" % [base, clean])
	var n := 2
	while FileAccess.file_exists(target):
		target = backup_dir.path_join("%s-%d_%s.db" % [base, n, clean])
		n += 1
	var t0 := Time.get_ticks_usec()
	if not exec("VACUUM INTO ?;", [ProjectSettings.globalize_path(target)]):
		if FileAccess.file_exists(target):
			DirAccess.remove_absolute(target)
		_log("warn", "sauvegarde « %s » impossible : %s" % [clean, last_error])
		return ""
	var removed := rotate_backups(now)
	_log("info", "sauvegarde %s (%d Ko, %.1f ms, %d ancienne(s) supprimée(s))" % [
		target.get_file(), _file_size(target) / 1024, (Time.get_ticks_usec() - t0) / 1000.0, removed])
	return target


## Sauvegardes de cette base, de la plus récente à la plus ancienne :
## [{path, file, unix (horodatage UTC du nom), tag}]. Les autres fichiers du dossier sont ignorés.
func list_backups() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if path.is_empty() or not DirAccess.dir_exists_absolute(backup_dir):
		return out
	var re := RegEx.create_from_string("^%s_(\\d{8})-(\\d{6})-(\\d{3})(?:-(\\d+))?_([a-z0-9-]+)\\.db$" % _stem().replace(".", "\\."))
	for f in DirAccess.get_files_at(backup_dir):
		var m := re.search(f)
		if m == null:
			continue
		var unix := _unix_from_stamp(m.get_string(1), m.get_string(2), m.get_string(3))
		if unix < 0.0:
			continue
		out.append({
			"path": backup_dir.path_join(f), "file": f, "unix": unix,
			"seq": int(m.get_string(4)) if not m.get_string(4).is_empty() else 1,
			"tag": m.get_string(5),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["unix"] != b["unix"]:
			return a["unix"] > b["unix"]
		return a["seq"] > b["seq"])
	return out


## Supprime les sauvegardes en trop : garde les KEEP_RECENT_BACKUPS plus récentes et la plus
## récente de chacun des KEEP_DAILY_DAYS derniers jours (jours locaux). now_unix < 0 : maintenant.
## Seuls les fichiers nommés comme des sauvegardes de cette base sont concernés.
## Renvoie le nombre de fichiers supprimés.
func rotate_backups(now_unix: float = -1.0) -> int:
	var items := list_backups()
	var now := now_unix if now_unix >= 0.0 else Time.get_unix_time_from_system()
	var today := _local_day(now)
	var keep := {}
	var days := {}
	for i in items.size():
		var it: Dictionary = items[i]
		if i < KEEP_RECENT_BACKUPS:
			keep[it["path"]] = true
		var d := _local_day(it["unix"])
		var age := today - d
		if age >= 0 and age < KEEP_DAILY_DAYS and not days.has(d):
			days[d] = true
			keep[it["path"]] = true
	var removed := 0
	for it in items:
		if not keep.has(it["path"]):
			if DirAccess.remove_absolute(it["path"]) == OK:
				removed += 1
			else:
				_log("warn", "suppression de l'ancienne sauvegarde %s impossible" % it["file"])
	return removed


## Restauration manuelle : vérifie l'intégrité de la sauvegarde valide la plus récente (sur une
## copie temporaire), met de côté le fichier actuel (et ses -wal/-shm) sous un nom horodaté, puis
## met la copie vérifiée à sa place. Si la base était ouverte, elle est rouverte.
## Si aucune sauvegarde valide n'existe, rien n'est modifié et la fonction renvoie false.
func restore_latest_backup() -> bool:
	if path.is_empty():
		_log("warn", "restauration impossible : aucune base désignée")
		return false
	var was_open := _db != null
	if was_open:
		if _tx_depth > 0:
			_db.query("ROLLBACK;")
			_tx_depth = 0
			_tx_failed.clear()
		_close_raw()
	var used := _restore_from_backups()
	if not used.is_empty():
		last_recovery = "restored"
		restored_from = used
		_log("warn", "base restaurée depuis %s ; ancien fichier conservé sous %s" % [used.get_file(), set_aside_path.get_file()])
	else:
		_log("warn", "aucune sauvegarde valide pour %s : base inchangée" % path)
	if was_open and not (_open_and_configure() and _bootstrap_meta()):
		_log("error", "réouverture après restauration impossible : %s" % last_error)
	return not used.is_empty()


# ---------------------------------------------------------------------------
# Sécurité des chemins
# ---------------------------------------------------------------------------

## Vrai si p désigne un fichier ou un dossier sous user://lumi/ : segments non vides, sans « . »
## ni « .. », caractères limités à [A-Za-z0-9_.-] (pas d'URI, pas de « :memory: »).
static func is_safe_path(p: String) -> bool:
	var prefix := ROOT_DIR + "/"
	if not p.begins_with(prefix):
		return false
	var rel := p.substr(prefix.length())
	if rel.is_empty() or rel.length() > 200:
		return false
	if _safe_re == null:
		_safe_re = RegEx.create_from_string("^[A-Za-z0-9_.\\-]+(/[A-Za-z0-9_.\\-]+)*$")
	if _safe_re.search(rel) == null:
		return false
	for part in rel.split("/"):
		if part == "." or part == "..":
			return false
	return true


# ---------------------------------------------------------------------------
# Interne : ouverture, contrôle de fichier, restauration
# ---------------------------------------------------------------------------

func _open_and_configure() -> bool:
	_db = ClassDB.instantiate("SQLite")
	_db.path = path
	_db.default_extension = ""
	_db.verbosity_level = 0
	_db.foreign_keys = true
	_tx_depth = 0
	_tx_failed.clear()
	if not _db.open_db():
		last_error = "open_db() a échoué"
		_db = null
		return false
	var jm := query("PRAGMA journal_mode=WAL;")
	var ok := not jm.is_empty() and str(jm[0].get("journal_mode", "")).to_lower() == "wal"
	ok = ok and exec("PRAGMA synchronous=NORMAL;") and exec("PRAGMA foreign_keys=ON;")
	ok = ok and exec("PRAGMA busy_timeout=3000;") and exec("PRAGMA journal_size_limit=%d;" % WAL_SIZE_LIMIT)
	if ok:
		var fk := query("PRAGMA foreign_keys;")
		ok = not fk.is_empty() and int(fk[0].get("foreign_keys", 0)) == 1
		if not ok:
			last_error = "clés étrangères non activées"
	if not ok:
		_close_raw()
	return ok


func _close_raw() -> void:
	if _db != null:
		_db.close_db()
		_db = null
	_tx_depth = 0
	_tx_failed.clear()


## Vérification préalable du fichier, sans SQLite. Renvoie "" si le fichier est absent (nouvelle
## base) ou plausible, sinon la raison du refus.
func _file_problem(p: String) -> String:
	if not FileAccess.file_exists(p):
		return ""
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return "fichier illisible (%s)" % error_string(FileAccess.get_open_error())
	var size := f.get_length()
	if size == 0:
		# Un fichier vide est une base vierge… sauf si des sauvegardes existent : il a été tronqué.
		return "fichier vide alors que des sauvegardes existent" if not list_backups().is_empty() else ""
	if size < 100:
		return "fichier tronqué (%d octets)" % size
	var h := f.get_buffer(100)
	for i in _MAGIC.size():
		if h[i] != _MAGIC[i]:
			return "en-tête « SQLite format 3 » absent"
	var page_size := (h[16] << 8) | h[17]
	if page_size == 1:
		page_size = 65536
	if page_size < 512 or page_size > 65536 or (page_size & (page_size - 1)) != 0:
		return "taille de page invalide (%d)" % page_size
	if not (h[18] in [1, 2]) or not (h[19] in [1, 2]):
		return "version de format invalide"
	if h[21] != 64 or h[22] != 32 or h[23] != 32:
		return "en-tête incohérent"
	if size % page_size != 0:
		return "taille de fichier incohérente (%d octets, pages de %d)" % [size, page_size]
	return ""


## Restauration automatique (appelée par open()). Met toujours de côté le fichier défectueux.
func _recover(reason: String) -> bool:
	_log("warn", "base « %s » invalide (%s) : restauration automatique" % [path, reason])
	_close_raw()
	var used := _restore_from_backups()
	if not used.is_empty():
		last_recovery = "restored"
		restored_from = used
		_log("warn", "base restaurée depuis %s ; fichier défectueux conservé sous %s" % [used.get_file(), set_aside_path.get_file()])
		return true
	if _any_db_file_exists(path) and _set_aside_current().is_empty():
		last_error = "impossible de mettre de côté le fichier défectueux"
		_log("error", last_error)
		return false
	last_recovery = "reset"
	_log("error", "aucune sauvegarde valide : nouvelle base vide (fichier défectueux conservé sous %s)" % set_aside_path.get_file())
	return true


## Cherche la sauvegarde valide la plus récente, la vérifie sur une copie temporaire, met de côté
## les fichiers actuels puis met la copie en place. Renvoie le chemin de la sauvegarde utilisée.
func _restore_from_backups() -> String:
	var tmp := "%s.restauration.tmp" % path
	for b in list_backups():
		_remove_db_files(tmp)
		var why := _file_problem(b["path"])
		if why.is_empty() and _file_size(b["path"]) <= 0:
			why = "fichier vide"
		if why.is_empty() and DirAccess.copy_absolute(b["path"], tmp) != OK:
			why = "copie impossible"
		if why.is_empty():
			why = _verify_copy(tmp)
		if not why.is_empty():
			_log("warn", "sauvegarde %s ignorée : %s" % [b["file"], why])
			continue
		if _any_db_file_exists(path) and _set_aside_current().is_empty():
			_remove_db_files(tmp)
			return ""
		if DirAccess.rename_absolute(tmp, path) != OK:
			_log("error", "mise en place de la sauvegarde %s impossible" % b["file"])
			_remove_db_files(tmp)
			return ""
		return b["path"]
	_remove_db_files(tmp)
	return ""


## Ouvre une copie avec une connexion séparée : intégrité complète et présence de meta.
func _verify_copy(p: String) -> String:
	var c = ClassDB.instantiate("SQLite")
	c.path = p
	c.default_extension = ""
	c.verbosity_level = 0
	if not c.open_db():
		return "ouverture impossible"
	var why := ""
	if not c.query("PRAGMA query_only=1;"):
		why = "base illisible"
	elif not c.query("PRAGMA integrity_check(5);"):
		why = "contrôle d'intégrité en échec"
	else:
		var rows: Array = c.query_result_by_reference
		if rows.size() != 1 or str(rows[0].values()[0]) != "ok":
			why = "intégrité : %s" % str(rows).left(200)
		elif not c.query("SELECT value FROM meta WHERE key = 'schema_version';") or c.query_result_by_reference.is_empty():
			why = "table meta absente"
	c.close_db()
	_remove_db_files(p, true)
	return why


## Renomme la base et ses fichiers annexes en <nom>.corrompu-<AAAAMMJJ-HHMMSS>.<ext>[-wal|-shm].
func _set_aside_current() -> String:
	var ext := path.get_extension()
	var base := "%s.corrompu-%s" % [path.get_basename(), _stamp_utc(Time.get_unix_time_from_system())]
	var target := base + ("." + ext if not ext.is_empty() else "")
	var n := 2
	while _any_db_file_exists(target):
		target = "%s-%d%s" % [base, n, ("." + ext if not ext.is_empty() else "")]
		n += 1
	for suffix in ["", "-wal", "-shm", "-journal"]:
		if FileAccess.file_exists(path + suffix):
			var err := DirAccess.rename_absolute(path + suffix, target + suffix)
			if err != OK:
				_log("error", "mise de côté de %s impossible (%s)" % [(path + suffix).get_file(), error_string(err)])
				if suffix.is_empty():
					return ""
	set_aside_path = target
	return target


func _any_db_file_exists(p: String) -> bool:
	for suffix in ["", "-wal", "-shm", "-journal"]:
		if FileAccess.file_exists(p + suffix):
			return true
	return false


func _remove_db_files(p: String, annexes_only := false) -> void:
	for suffix in ["-wal", "-shm", "-journal"] if annexes_only else ["", "-wal", "-shm", "-journal"]:
		if FileAccess.file_exists(p + suffix):
			DirAccess.remove_absolute(p + suffix)


# ---------------------------------------------------------------------------
# Interne : divers
# ---------------------------------------------------------------------------

func _stem() -> String:
	return path.get_file().get_basename()


static func _param_problem(params: Array) -> String:
	for i in params.size():
		match typeof(params[i]):
			TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_PACKED_BYTE_ARRAY:
				pass
			_:
				return "paramètre n°%d de type %s non pris en charge (l'encoder, en JSON par exemple)" % [i + 1, type_string(typeof(params[i]))]
	return ""


func _fail(msg: String, sql: String) -> void:
	last_error = msg
	error_count += 1
	if _tx_depth > 0:
		_tx_failed[_tx_depth - 1] = true
	_log("error", "erreur SQL : %s — requête : %s" % [msg, sql.strip_edges().left(200)])


func _refuse(msg: String) -> bool:
	last_error = msg
	_log("error", msg)
	return false


static func _clean_tag(tag: String) -> String:
	var out := ""
	for ch in tag.to_lower():
		out += ch if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "-" else "-"
	while out.contains("--"):
		out = out.replace("--", "-")
	out = out.trim_prefix("-").trim_suffix("-").left(24).trim_suffix("-")
	return out if not out.is_empty() else "auto"


static func _stamp_utc(unix: float) -> String:
	var d := Time.get_datetime_dict_from_unix_time(int(floor(unix)))
	return "%04d%02d%02d-%02d%02d%02d" % [d["year"], d["month"], d["day"], d["hour"], d["minute"], d["second"]]


static func _stamp_utc_ms(unix: float) -> String:
	return "%s-%03d" % [_stamp_utc(unix), clampi(int((unix - floor(unix)) * 1000.0), 0, 999)]


static func _unix_from_stamp(ymd: String, hms: String, ms: String) -> float:
	var d := {
		"year": ymd.substr(0, 4).to_int(), "month": ymd.substr(4, 2).to_int(), "day": ymd.substr(6, 2).to_int(),
		"hour": hms.substr(0, 2).to_int(), "minute": hms.substr(2, 2).to_int(), "second": hms.substr(4, 2).to_int(),
	}
	if d["month"] < 1 or d["month"] > 12 or d["day"] < 1 or d["day"] > 31 or d["hour"] > 23 or d["minute"] > 59 or d["second"] > 60:
		return -1.0
	return float(Time.get_unix_time_from_datetime_dict(d)) + ms.to_int() / 1000.0


## Jour calendaire local (fuseau du système) d'un instant Unix : sert à la rotation quotidienne.
static func _local_day(unix: float) -> int:
	var bias_min := int(Time.get_time_zone_from_system().get("bias", 0))
	return int(floor((unix + bias_min * 60.0) / 86400.0))


static func _file_size(p: String) -> int:
	if not FileAccess.file_exists(p):
		return -1
	var f := FileAccess.open(p, FileAccess.READ)
	return f.get_length() if f != null else -1


## Journalise via l'autoload « Log » s'il est présent (résolu à l'exécution).
static func _log(level: String, msg: String) -> void:
	var l := _autoload("Log")
	if l != null:
		l.call(level, _LOG_TAG, msg)
	elif level == "error" or level == "warn":
		printerr("[%s] %s" % [_LOG_TAG, msg])
	else:
		print("[%s] %s" % [_LOG_TAG, msg])


static func _autoload(node_name: String) -> Node:
	var ml := Engine.get_main_loop()
	if not (ml is SceneTree):
		return null
	var root: Window = (ml as SceneTree).root
	if root == null or not is_instance_valid(root):
		return null
	return root.get_node_or_null(NodePath(node_name))
