class_name MemoryStore
extends RefCounted
## Mémoire persistante de Lumi : API de haut niveau sur LumiDB (contrat §7).
##
## Écritures :
## - fréquentes (expériences, instances, essais de compétences, métriques, visites, journal) :
##   placées dans une file en mémoire, vidée en UNE transaction par flush(), appelé par
##   l'appelant ou toutes les FLUSH_INTERVAL s via tick(delta). Jamais d'écriture par image.
##   Les mises à jour successives d'une même instance sont fusionnées dans la file.
## - rares ou qui renvoient un identifiant (épisodes, concepts, lieux, messages, social,
##   instantanés, meta) : immédiates.
## Lectures : la file est d'abord vidée (on relit toujours ce qu'on vient d'écrire).
##
## Colonnes JSON (TEXT) : to_json()/from_json() relisent les valeurs à l'identique, types
## compris : entiers et flottants distingués, flottants en pleine précision, Vector2/3/4, Color,
## Quaternion, Transform…, tableaux compactés (Packed*Array) et dictionnaires à clés non
## textuelles. NaN et infinis deviennent null.
##
## Ordre des résultats : les recherches de souvenirs (recent_episodes, episodes_with,
## experiences_for) vont du plus récent au plus ancien ; les séries (recent_messages,
## skill_attempts, metric_series, journal_for_day, episodes_between) sont chronologiques.
## Temps : SimClock.world_time (secondes locales) ; jour = floor(t / 86400) comme
## SimClock.day_index(). Un paramètre t = NAN signifie « maintenant ».

const FLUSH_INTERVAL := 5.0
## Taille de file à partir de laquelle tick() vide sans attendre l'intervalle.
const QUEUE_FLUSH_SIZE := 2000
## Taille maximale de la file : au-delà, vidage immédiat (ou abandon des plus anciennes
## écritures si la base est inutilisable).
const QUEUE_HARD_LIMIT := 20000
const DAY := 86400.0
const ROLES := ["owner", "lumi"]
const MAX_MESSAGE_CHARS := 4000
const _LOG_TAG := "memoire"
const _RESERVED_META := ["schema_version"]

## Version 1 du schéma. Une migration appliquée ne se modifie plus : ajouter une étape à la fin.
const _SCHEMA_V1 := [
	"""CREATE TABLE episodes (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		t_start REAL NOT NULL,
		t_end REAL NOT NULL,
		place TEXT NOT NULL DEFAULT '',
		kind TEXT NOT NULL DEFAULT '',
		summary TEXT NOT NULL DEFAULT '',
		valence REAL NOT NULL DEFAULT 0 CHECK (valence BETWEEN -1 AND 1),
		arousal REAL NOT NULL DEFAULT 0 CHECK (arousal BETWEEN 0 AND 1),
		importance REAL NOT NULL DEFAULT 0 CHECK (importance BETWEEN 0 AND 1),
		entities TEXT NOT NULL DEFAULT '[]' CHECK (json_valid(entities)),
		simulated INTEGER NOT NULL DEFAULT 0 CHECK (simulated IN (0, 1)),
		CHECK (t_end >= t_start)
	) STRICT;""",
	"CREATE INDEX idx_episodes_t ON episodes (t_start);",
	"CREATE INDEX idx_episodes_kind_t ON episodes (kind, t_start);",
	"""CREATE TABLE experiences (
		id INTEGER PRIMARY KEY,
		t REAL NOT NULL,
		verb TEXT NOT NULL CHECK (verb <> ''),
		instance_key TEXT NOT NULL DEFAULT '',
		concept_id INTEGER,
		appearance TEXT NOT NULL DEFAULT '[]' CHECK (json_valid(appearance)),
		context TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(context)),
		effects TEXT NOT NULL DEFAULT '[]' CHECK (json_valid(effects)),
		predicted TEXT NOT NULL DEFAULT '[]' CHECK (json_valid(predicted)),
		surprise REAL NOT NULL DEFAULT 0,
		reward REAL NOT NULL DEFAULT 0
	) STRICT;""",
	"CREATE INDEX idx_experiences_verb_t ON experiences (verb, t);",
	"CREATE INDEX idx_experiences_concept_t ON experiences (concept_id, t);",
	"CREATE INDEX idx_experiences_t ON experiences (t);",
	"""CREATE TABLE concepts (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		name TEXT,
		prototype TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(prototype)),
		count INTEGER NOT NULL DEFAULT 0 CHECK (count >= 0),
		props_learned TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(props_learned)),
		valence REAL NOT NULL DEFAULT 0 CHECK (valence BETWEEN -1 AND 1),
		first_seen REAL NOT NULL,
		last_seen REAL NOT NULL
	) STRICT;""",
	"CREATE INDEX idx_concepts_name ON concepts (name);",
	"""CREATE TABLE instances (
		key TEXT PRIMARY KEY NOT NULL CHECK (key <> ''),
		concept_id INTEGER,
		last_pos TEXT NOT NULL DEFAULT '{"@Vector3":[0.0,0.0,0.0]}' CHECK (json_valid(last_pos)),
		last_seen REAL NOT NULL DEFAULT 0,
		times_seen INTEGER NOT NULL DEFAULT 0 CHECK (times_seen >= 0),
		notes TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(notes))
	) STRICT;""",
	"CREATE INDEX idx_instances_concept ON instances (concept_id);",
	"""CREATE TABLE places (
		id INTEGER PRIMARY KEY AUTOINCREMENT,
		name TEXT,
		x REAL NOT NULL,
		z REAL NOT NULL,
		kind TEXT NOT NULL DEFAULT '',
		visits INTEGER NOT NULL DEFAULT 0 CHECK (visits >= 0),
		last_visit REAL NOT NULL DEFAULT 0,
		valence REAL NOT NULL DEFAULT 0 CHECK (valence BETWEEN -1 AND 1)
	) STRICT;""",
	"CREATE INDEX idx_places_name ON places (name);",
	"""CREATE TABLE skills (
		name TEXT PRIMARY KEY NOT NULL CHECK (name <> ''),
		params TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(params)),
		attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
		successes INTEGER NOT NULL DEFAULT 0 CHECK (successes >= 0 AND successes <= attempts),
		updated REAL NOT NULL DEFAULT 0
	) STRICT;""",
	"""CREATE TABLE skill_attempts (
		id INTEGER PRIMARY KEY,
		t REAL NOT NULL,
		skill TEXT NOT NULL REFERENCES skills (name) ON UPDATE CASCADE ON DELETE CASCADE,
		context TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(context)),
		action TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(action)),
		outcome TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(outcome)),
		success INTEGER NOT NULL DEFAULT 0 CHECK (success IN (0, 1))
	) STRICT;""",
	"CREATE INDEX idx_skill_attempts_skill_t ON skill_attempts (skill, t);",
	"""CREATE TABLE social (
		key TEXT PRIMARY KEY NOT NULL CHECK (key <> ''),
		value TEXT NOT NULL CHECK (json_valid(value)),
		updated REAL NOT NULL DEFAULT 0
	) STRICT;""",
	"""CREATE TABLE messages (
		id INTEGER PRIMARY KEY,
		t REAL NOT NULL,
		role TEXT NOT NULL CHECK (role IN ('owner', 'lumi')),
		text TEXT NOT NULL,
		intent TEXT NOT NULL DEFAULT '{}' CHECK (json_valid(intent))
	) STRICT;""",
	"CREATE INDEX idx_messages_t ON messages (t);",
	"""CREATE TABLE journal (
		id INTEGER PRIMARY KEY,
		t REAL NOT NULL,
		day INTEGER NOT NULL,
		kind TEXT NOT NULL DEFAULT '',
		text TEXT NOT NULL CHECK (text <> ''),
		simulated INTEGER NOT NULL DEFAULT 0 CHECK (simulated IN (0, 1))
	) STRICT;""",
	"CREATE INDEX idx_journal_day_t ON journal (day, t);",
	"""CREATE TABLE metrics (
		id INTEGER PRIMARY KEY,
		t REAL NOT NULL,
		name TEXT NOT NULL CHECK (name <> ''),
		value REAL NOT NULL
	) STRICT;""",
	"CREATE INDEX idx_metrics_name_t ON metrics (name, t);",
	"""CREATE TABLE snapshots (
		name TEXT PRIMARY KEY NOT NULL CHECK (name <> ''),
		data TEXT NOT NULL CHECK (json_valid(data)),
		t REAL NOT NULL DEFAULT 0
	) STRICT;""",
]
const MIGRATIONS := [_SCHEMA_V1]

const _EPISODE_COLS := "id, t_start, t_end, place, kind, summary, valence, arousal, importance, entities, simulated"
const _EXPERIENCE_COLS := "id, t, verb, instance_key, concept_id, appearance, context, effects, predicted, surprise, reward"
const _CONCEPT_COLS := "id, name, prototype, count, props_learned, valence, first_seen, last_seen"
const _CONCEPT_FIELDS := ["name", "prototype", "count", "props_learned", "valence", "first_seen", "last_seen"]
const _EPISODE_FIELDS := ["t_start", "t_end", "place", "kind", "summary", "valence", "arousal", "importance", "entities", "simulated"]
## Types sérialisés par leurs composantes numériques (var_to_str : flottants 32 bits exacts).
const _NUMERIC_TYPES := [
	TYPE_VECTOR2, TYPE_VECTOR2I, TYPE_VECTOR3, TYPE_VECTOR3I, TYPE_VECTOR4, TYPE_VECTOR4I,
	TYPE_COLOR, TYPE_QUATERNION, TYPE_RECT2, TYPE_RECT2I, TYPE_PLANE, TYPE_AABB, TYPE_BASIS,
	TYPE_TRANSFORM2D, TYPE_TRANSFORM3D, TYPE_PROJECTION, TYPE_PACKED_FLOAT32_ARRAY,
	TYPE_PACKED_FLOAT64_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY,
	TYPE_PACKED_VECTOR4_ARRAY, TYPE_PACKED_COLOR_ARRAY,
]
const _TAG_SIZES := {
	"Vector2": 2, "Vector2i": 2, "Vector3": 3, "Vector3i": 3, "Vector4": 4, "Vector4i": 4,
	"Color": 4, "Quaternion": 4, "Rect2": 4, "Rect2i": 4, "Plane": 4, "AABB": 6, "Basis": 9,
	"Transform2D": 6, "Transform3D": 12, "Projection": 16,
}

var db: LumiDB
## Durée du dernier vidage de la file (ms) et nombre total d'écritures rejetées par la base.
var last_flush_ms := 0.0
var rejected_writes := 0

var _queue: Array[Dictionary] = []
var _upserts := {}  # "table|clé" -> opération en file (fusion des mises à jour)
var _since_flush := 0.0

static var _num_re: RegEx
static var _warned := {}


func _init(p_db: LumiDB = null) -> void:
	db = p_db if p_db != null else LumiDB.new()


# ---------------------------------------------------------------------------
# Cycle de vie
# ---------------------------------------------------------------------------

## Ouvre la base (restauration automatique si besoin) et applique les migrations.
func open(p_path: String = LumiDB.DEFAULT_PATH) -> bool:
	if not db.open(p_path):
		return false
	if not db.migrate(MIGRATIONS):
		_log("error", "schéma de la mémoire non appliqué : %s" % db.last_error)
		db.close()
		return false
	return true


## Vide la file puis ferme proprement la base.
func close() -> void:
	if is_open():
		flush()
		db.close()


func is_open() -> bool:
	return db != null and db.is_open()


func pending_writes() -> int:
	return _queue.size()


## À appeler à chaque image par le propriétaire du store : vide la file toutes les
## FLUSH_INTERVAL secondes (ou plus tôt si elle dépasse QUEUE_FLUSH_SIZE).
func tick(delta: float) -> void:
	_since_flush += delta
	if _since_flush >= FLUSH_INTERVAL or _queue.size() >= QUEUE_FLUSH_SIZE:
		if _queue.is_empty():
			_since_flush = 0.0
		else:
			flush()


## Écrit toute la file en une transaction. Une écriture rejetée (contrainte) est journalisée
## et abandonnée, les autres sont validées ; si la validation elle-même échoue, la file est
## conservée pour un nouvel essai. Renvoie true si tout a été écrit.
func flush() -> bool:
	_since_flush = 0.0
	if _queue.is_empty():
		return true
	if not is_open():
		return false
	var t0 := Time.get_ticks_usec()
	var failed := MemoryStore._write_ops(db, _queue)
	if failed < 0:
		_log("error", "vidage de la file en échec : %d écriture(s) gardée(s) pour un nouvel essai" % _queue.size())
		return false
	var n := _queue.size()
	_queue.clear()
	_upserts.clear()
	last_flush_ms = (Time.get_ticks_usec() - t0) / 1000.0
	if failed > 0:
		rejected_writes += failed
		_log("warn", "%d écriture(s) sur %d rejetée(s) par la base (voir les erreurs SQL)" % [failed, n])
	return failed == 0


## Écrit les opérations en une transaction. Renvoie le nombre d'écritures rejetées, ou −1 si la
## transaction n'a pas pu être ouverte ou validée (rien n'est alors écrit). Statique : utilisable
## pendant la libération de l'objet, où les méthodes de self ne sont plus appelables.
static func _write_ops(p_db: LumiDB, ops: Array) -> int:
	if not p_db.begin():
		return -1
	var failed := 0
	for op in ops:
		var ok: bool
		if op.has("table"):
			var built := MemoryStore._build_upsert(op["table"], op["key_col"], op["fields"], op["update"])
			ok = p_db.exec(built[0], built[1])
		else:
			ok = p_db.exec(op["sql"], op["params"])
		if not ok:
			failed += 1
	return failed if p_db.commit() else -1


func _notification(what: int) -> void:
	# Filet de sécurité : ne pas perdre la file si l'objet est libéré sans close().
	if what == NOTIFICATION_PREDELETE and not _queue.is_empty() and db != null and db.is_open():
		MemoryStore._write_ops(db, _queue)


# ---------------------------------------------------------------------------
# Épisodes (mémoire épisodique)
# ---------------------------------------------------------------------------

## d : t_start (ou t), t_end, place (texte), kind, summary, valence (−1..1), arousal (0..1),
## importance (0..1), entities (Array), simulated (bool). Renvoie l'id (−1 en cas d'échec).
func add_episode(d: Dictionary) -> int:
	var f := _episode_fields(d, true)
	var cols := PackedStringArray(f.keys())
	var ok := db.exec("INSERT INTO episodes (%s) VALUES (%s);" % [", ".join(cols), _marks(cols.size())], f.values())
	return db.last_insert_rowid() if ok else -1


## Met à jour les champs fournis d'un épisode (consolidation). Renvoie true si l'épisode existe.
func update_episode(id: int, d: Dictionary) -> bool:
	var f := _episode_fields(d, false)
	if f.is_empty():
		return false
	var sets := PackedStringArray()
	for c in f:
		sets.append("%s = ?" % c)
	var params: Array = f.values()
	params.append(id)
	return db.exec("UPDATE episodes SET %s WHERE id = ?;" % ", ".join(sets), params) and db.changes() > 0


## Oubli d'épisodes (consolidation pendant le sommeil). Renvoie le nombre supprimé.
func delete_episodes(ids: Array) -> int:
	var clean := []
	for v in ids:
		if v is int:
			clean.append(v)
	if clean.is_empty():
		return 0
	if not db.exec("DELETE FROM episodes WHERE id IN (%s);" % _marks(clean.size()), clean):
		return 0
	return db.changes()


## Les n épisodes les plus récents (du plus récent au plus ancien).
func recent_episodes(n: int = 10) -> Array[Dictionary]:
	return _episode_rows("SELECT %s FROM episodes ORDER BY t_start DESC, id DESC LIMIT ?;" % _EPISODE_COLS, [n])


## Épisodes dont le résumé, le lieu ou les entités contiennent le mot ou la clé (LIKE,
## insensible à la casse pour l'ASCII), du plus récent au plus ancien.
func episodes_with(word_or_key: String, n: int = 10) -> Array[Dictionary]:
	var w := word_or_key.strip_edges()
	if w.is_empty():
		var none: Array[Dictionary] = []
		return none
	var pat := "%" + _like_escape(w) + "%"
	return _episode_rows(("SELECT %s FROM episodes WHERE summary LIKE ?1 ESCAPE '\\' OR place LIKE ?1 ESCAPE '\\' "
		+ "OR entities LIKE ?1 ESCAPE '\\' ORDER BY t_start DESC, id DESC LIMIT ?2;") % _EPISODE_COLS, [pat, n])


## Épisodes commencés dans [t0, t1[, chronologiques.
func episodes_between(t0: float, t1: float, n: int = 500) -> Array[Dictionary]:
	return _episode_rows("SELECT %s FROM episodes WHERE t_start >= ? AND t_start < ? ORDER BY t_start, id LIMIT ?;" % _EPISODE_COLS, [t0, t1, n])


# ---------------------------------------------------------------------------
# Expériences (verbe × objet × effets)
# ---------------------------------------------------------------------------

## Mis en file. d : verb (obligatoire), t, instance_key, concept_id (−1 = inconnu), appearance,
## context, effects, predicted (tableaux ou dictionnaires quelconques), surprise, reward.
func add_experience(d: Dictionary) -> void:
	var verb := _s(d.get("verb", "")).strip_edges()
	if verb.is_empty():
		_log("warn", "expérience sans verbe ignorée")
		return
	var cid := _i(d.get("concept_id", -1), -1)
	_enqueue("INSERT INTO experiences (t, verb, instance_key, concept_id, appearance, context, effects, predicted, surprise, reward) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);", [
		_t(_f(d.get("t", NAN), NAN)), verb, _s(d.get("instance_key", "")), cid if cid >= 0 else null,
		to_json(d.get("appearance", [])), to_json(d.get("context", {})), to_json(d.get("effects", [])),
		to_json(d.get("predicted", [])), _f(d.get("surprise", 0.0)), _f(d.get("reward", 0.0))])


## Expériences filtrées par verbe ("" = tous) et/ou concept (−1 = tous), les plus récentes
## d'abord. concept_id vaut −1 quand il est inconnu.
func experiences_for(verb: String = "", concept_id: int = -1, n: int = 50) -> Array[Dictionary]:
	var where := PackedStringArray()
	var params := []
	if not verb.is_empty():
		where.append("verb = ?")
		params.append(verb)
	if concept_id >= 0:
		where.append("concept_id = ?")
		params.append(concept_id)
	params.append(n)
	var sql := "SELECT %s FROM experiences%s ORDER BY t DESC, id DESC LIMIT ?;" % [
		_EXPERIENCE_COLS, (" WHERE " + " AND ".join(where)) if not where.is_empty() else ""]
	var rows := _select(sql, params, ["appearance", "context", "effects", "predicted"])
	for r in rows:
		r["concept_id"] = _i(r["concept_id"], -1)
	return rows


## Ne garde que les `keep` expériences les plus récentes (borne la taille de la base).
## Renvoie le nombre de lignes supprimées.
func prune_experiences(keep: int) -> int:
	_sync()
	var ok := db.exec("DELETE FROM experiences;") if keep <= 0 else \
		db.exec("DELETE FROM experiences WHERE id < (SELECT id FROM experiences ORDER BY id DESC LIMIT 1 OFFSET ?);", [keep - 1])
	if not ok:
		return 0
	return db.changes()


# ---------------------------------------------------------------------------
# Concepts et instances (mémoire sémantique)
# ---------------------------------------------------------------------------

## Crée (sans id) ou met à jour (id fourni : seuls les champs fournis changent) un concept.
## d : id, name, prototype, count, props_learned, valence, first_seen, last_seen.
## Renvoie l'id (−1 en cas d'échec).
func upsert_concept(d: Dictionary) -> int:
	var now := world_now()
	var provided := {}
	for k in _CONCEPT_FIELDS:
		if d.has(k):
			provided[k] = _concept_value(k, d[k], now)
	var fields := provided.duplicate()
	if not fields.has("first_seen"):
		fields["first_seen"] = fields.get("last_seen", now)
	if not fields.has("last_seen"):
		fields["last_seen"] = fields["first_seen"]
	var id := _i(d.get("id", -1), -1)
	if id < 0:
		var cols := PackedStringArray(fields.keys())
		if not db.exec("INSERT INTO concepts (%s) VALUES (%s);" % [", ".join(cols), _marks(cols.size())], fields.values()):
			return -1
		return db.last_insert_rowid()
	fields["id"] = id
	var built := _build_upsert("concepts", "id", fields, provided)
	return id if db.exec(built[0], built[1]) else -1


## Tous les concepts, par id croissant (name vaut "" tant que non nommé).
func concepts() -> Array[Dictionary]:
	return _concept_rows("ORDER BY id", [])


func concept(id: int) -> Dictionary:
	var rows := _concept_rows("WHERE id = ?", [id])
	return rows[0] if not rows.is_empty() else {}


## Donne (ou retire, avec "") un nom à un concept. Renvoie true si le concept existe.
func set_concept_name(id: int, concept_name: String) -> bool:
	var n := concept_name.strip_edges()
	return db.exec("UPDATE concepts SET name = ? WHERE id = ?;", [n if not n.is_empty() else null, id]) and db.changes() > 0


## Concept portant ce nom (insensible à la casse, accents compris) ; le plus vu s'il y en a
## plusieurs. {} si aucun.
func concept_by_name(concept_name: String) -> Dictionary:
	var n := concept_name.strip_edges()
	if n.is_empty():
		return {}
	var rows := _concept_rows("WHERE name = ? ORDER BY count DESC, id LIMIT 1", [n])
	if not rows.is_empty():
		return rows[0]
	var key := n.to_lower()
	for r in _concept_rows("WHERE name IS NOT NULL ORDER BY count DESC, id", []):
		if str(r["name"]).strip_edges().to_lower() == key:
			return r
	return {}


## Mis en file (mises à jour fusionnées par clé). d : key (obligatoire), concept_id, last_pos
## (Vector3), last_seen, times_seen, notes (Dictionary). Seuls les champs fournis changent.
func upsert_instance(d: Dictionary) -> void:
	var key := _s(d.get("key", "")).strip_edges()
	if key.is_empty():
		_log("warn", "instance sans clé ignorée")
		return
	var f := {}
	if d.has("concept_id"):
		var c := _i(d["concept_id"], -1)
		f["concept_id"] = c if c >= 0 else null
	if d.has("last_pos"):
		f["last_pos"] = to_json(_vec3(d["last_pos"]))
	if d.has("last_seen"):
		f["last_seen"] = _f(d["last_seen"], world_now())
	if d.has("times_seen"):
		f["times_seen"] = maxi(0, _i(d["times_seen"], 0))
	if d.has("notes"):
		f["notes"] = to_json(d["notes"])
	_enqueue_upsert("instances", "key", key, f)


## {key, concept_id (−1 si inconnu), last_pos: Vector3, last_seen, times_seen, notes} ou {}.
func instance(key: String) -> Dictionary:
	var rows := _select("SELECT key, concept_id, last_pos, last_seen, times_seen, notes FROM instances WHERE key = ?;", [key], ["last_pos", "notes"])
	if rows.is_empty():
		return {}
	var r := rows[0]
	r["concept_id"] = _i(r["concept_id"], -1)
	r["last_pos"] = _vec3(r["last_pos"])
	return r


## Oublie une instance (objet mangé, disparu…). Renvoie true si elle existait.
func forget_instance(key: String) -> bool:
	_sync()
	return db.exec("DELETE FROM instances WHERE key = ?;", [key]) and db.changes() > 0


# ---------------------------------------------------------------------------
# Lieux
# ---------------------------------------------------------------------------

## d : name, x, z (ou pos: Vector3), kind, valence, visits, last_visit. Renvoie l'id.
func add_place(d: Dictionary) -> int:
	var pos := _vec3(d["pos"]) if d.has("pos") else Vector3(_f(d.get("x", 0.0)), 0.0, _f(d.get("z", 0.0)))
	var place_name := _s(d.get("name", "")).strip_edges()
	var ok := db.exec("INSERT INTO places (name, x, z, kind, visits, last_visit, valence) VALUES (?, ?, ?, ?, ?, ?, ?);", [
		place_name if not place_name.is_empty() else null, pos.x, pos.z, _s(d.get("kind", "")),
		maxi(0, _i(d.get("visits", 0), 0)), _f(d.get("last_visit", 0.0)), clampf(_f(d.get("valence", 0.0)), -1.0, 1.0)])
	return db.last_insert_rowid() if ok else -1


## Mis en file : une visite de plus ; valence (−1..1) remplacée si fournie.
func visit_place(id: int, t: float = NAN, valence: float = NAN) -> void:
	if is_finite(valence):
		_enqueue("UPDATE places SET visits = visits + 1, last_visit = ?, valence = ? WHERE id = ?;", [_t(t), clampf(valence, -1.0, 1.0), id])
	else:
		_enqueue("UPDATE places SET visits = visits + 1, last_visit = ? WHERE id = ?;", [_t(t), id])


func places() -> Array[Dictionary]:
	var rows := _select("SELECT id, name, x, z, kind, visits, last_visit, valence FROM places ORDER BY id;")
	for r in rows:
		r["name"] = _s(r["name"])
	return rows


func set_place_name(id: int, place_name: String) -> bool:
	var n := place_name.strip_edges()
	return db.exec("UPDATE places SET name = ? WHERE id = ?;", [n if not n.is_empty() else null, id]) and db.changes() > 0


# ---------------------------------------------------------------------------
# Compétences
# ---------------------------------------------------------------------------

## {name, params, attempts, successes, success_rate, updated} ou {} si inconnue.
func skill_stats(skill_name: String) -> Dictionary:
	var rows := _select("SELECT name, params, attempts, successes, updated FROM skills WHERE name = ?;", [skill_name], ["params"])
	if rows.is_empty():
		return {}
	var r := rows[0]
	r["success_rate"] = float(r["successes"]) / float(r["attempts"]) if int(r["attempts"]) > 0 else 0.0
	return r


## Mis en file : paramètres de la politique (et, si ≥ 0, compteurs absolus).
## Les compteurs sont sinon tenus par add_skill_attempt().
func update_skill(skill_name: String, params: Dictionary, attempts: int = -1, successes: int = -1) -> void:
	var n := skill_name.strip_edges()
	if n.is_empty():
		_log("warn", "compétence sans nom ignorée")
		return
	var f := {"name": n, "params": to_json(params), "updated": world_now()}
	if attempts >= 0:
		f["attempts"] = attempts
		if successes >= 0:
			f["successes"] = mini(successes, attempts)
	elif successes >= 0:
		_log("warn", "update_skill : successes sans attempts ignoré")
	var update := f.duplicate()
	update.erase("name")
	var built := _build_upsert("skills", "name", f, update)
	_enqueue(built[0], built[1])


## Mis en file : un essai réel (contexte, action, résultat, réussite). Crée la compétence au
## besoin et incrémente ses compteurs dans la même transaction.
func add_skill_attempt(skill: String, context: Dictionary, action: Dictionary, outcome: Dictionary, success: bool, t: float = NAN) -> void:
	var n := skill.strip_edges()
	if n.is_empty():
		_log("warn", "essai de compétence sans nom ignoré")
		return
	var tt := _t(t)
	_enqueue("INSERT INTO skills (name, updated) VALUES (?, ?) ON CONFLICT (name) DO NOTHING;", [n, tt])
	_enqueue("INSERT INTO skill_attempts (t, skill, context, action, outcome, success) VALUES (?, ?, ?, ?, ?, ?);", [
		tt, n, to_json(context), to_json(action), to_json(outcome), 1 if success else 0])
	_enqueue("UPDATE skills SET attempts = attempts + 1, successes = successes + ?, updated = ? WHERE name = ?;", [1 if success else 0, tt, n])


## Les n derniers essais, chronologiques : [{id, t, skill, context, action, outcome, success}].
func skill_attempts(skill_name: String, n: int = 50) -> Array[Dictionary]:
	var rows := _select("SELECT * FROM (SELECT id, t, skill, context, action, outcome, success FROM skill_attempts WHERE skill = ? ORDER BY t DESC, id DESC LIMIT ?) ORDER BY t, id;", [skill_name, n], ["context", "action", "outcome"])
	for r in rows:
		r["success"] = int(r["success"]) == 1
	return rows


# ---------------------------------------------------------------------------
# Mémoire sociale et messages
# ---------------------------------------------------------------------------

func social_get(key: String, default: Variant = null) -> Variant:
	var rows := _select("SELECT value FROM social WHERE key = ?;", [key], ["value"])
	return rows[0]["value"] if not rows.is_empty() else default


## Enregistre un fait social (valeur JSON quelconque) ; null efface la clé.
func social_set(key: String, value: Variant) -> bool:
	var k := key.strip_edges()
	if k.is_empty():
		return false
	if value == null:
		return db.exec("DELETE FROM social WHERE key = ?;", [k])
	return db.exec("INSERT INTO social (key, value, updated) VALUES (?, ?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value, updated = excluded.updated;", [k, to_json(value), world_now()])


## Tous les faits sociaux {clé: valeur}.
func social_all() -> Dictionary:
	var out := {}
	for r in _select("SELECT key, value FROM social ORDER BY key;", [], ["value"]):
		out[r["key"]] = r["value"]
	return out


## role : "owner" ou "lumi". Renvoie l'id (−1 si refusé).
func add_message(role: String, text: String, intent: Dictionary = {}) -> int:
	if not role in ROLES:
		_log("warn", "message refusé : rôle inconnu « %s »" % role)
		return -1
	var tx := text.strip_edges().left(MAX_MESSAGE_CHARS)
	if tx.is_empty():
		return -1
	var ok := db.exec("INSERT INTO messages (t, role, text, intent) VALUES (?, ?, ?, ?);", [world_now(), role, tx, to_json(intent)])
	return db.last_insert_rowid() if ok else -1


## Les n derniers messages, dans l'ordre de la conversation : [{id, t, role, text, intent}].
func recent_messages(n: int = 20) -> Array[Dictionary]:
	return _select("SELECT * FROM (SELECT id, t, role, text, intent FROM messages ORDER BY id DESC LIMIT ?) ORDER BY id;", [n], ["intent"])


## Messages échangés dans [t0, t1[, dans l'ordre de la conversation.
func messages_between(t0: float, t1: float, n: int = 1000) -> Array[Dictionary]:
	return _select("SELECT id, t, role, text, intent FROM messages WHERE t >= ? AND t < ? ORDER BY id LIMIT ?;", [t0, t1, n], ["intent"])


# ---------------------------------------------------------------------------
# Journal de vie, métriques
# ---------------------------------------------------------------------------

## Mis en file. simulated : entrée produite pendant l'absence (simulation hors ligne).
func add_journal(text: String, kind: String, simulated := false, t: float = NAN) -> void:
	var tx := text.strip_edges()
	if tx.is_empty():
		return
	var tt := _t(t)
	_enqueue("INSERT INTO journal (t, day, kind, text, simulated) VALUES (?, ?, ?, ?, ?);", [tt, day_of(tt), kind.strip_edges(), tx, 1 if simulated else 0])


## Les n derniers jours ayant des entrées, du plus récent au plus ancien :
## [{day, entries, simulated_entries, first_t, last_t}].
func journal_days(n: int = 7) -> Array[Dictionary]:
	return _select("SELECT day, COUNT(*) AS entries, SUM(simulated) AS simulated_entries, MIN(t) AS first_t, MAX(t) AS last_t FROM journal GROUP BY day ORDER BY day DESC LIMIT ?;", [n])


## Entrées d'un jour, chronologiques : [{id, t, day, kind, text, simulated: bool}].
func journal_for_day(day: int) -> Array[Dictionary]:
	var rows := _select("SELECT id, t, day, kind, text, simulated FROM journal WHERE day = ? ORDER BY t, id;", [day])
	for r in rows:
		r["simulated"] = int(r["simulated"]) == 1
	return rows


## Mis en file : un point de la série « name » (valeur finie).
func add_metric(metric_name: String, value: float, t: float = NAN) -> void:
	if metric_name.strip_edges().is_empty() or not is_finite(value):
		_log("warn", "métrique ignorée (nom vide ou valeur non finie) : %s" % metric_name)
		return
	_enqueue("INSERT INTO metrics (t, name, value) VALUES (?, ?, ?);", [_t(t), metric_name.strip_edges(), value])


## Les n derniers points de la série, chronologiques : [{t, value}].
func metric_series(metric_name: String, n: int = 100) -> Array[Dictionary]:
	return _select("SELECT t, value FROM (SELECT t, value, id FROM metrics WHERE name = ? ORDER BY t DESC, id DESC LIMIT ?) ORDER BY t, id;", [metric_name, n])


# ---------------------------------------------------------------------------
# Instantanés et méta
# ---------------------------------------------------------------------------

## État sérialisé d'un module (esprit, modèles appris…), remplacé à chaque appel.
func save_snapshot(snapshot_name: String, data: Dictionary) -> bool:
	var n := snapshot_name.strip_edges()
	if n.is_empty():
		return false
	return db.exec("INSERT INTO snapshots (name, data, t) VALUES (?, ?, ?) ON CONFLICT (name) DO UPDATE SET data = excluded.data, t = excluded.t;", [n, to_json(data), world_now()])


## {} si l'instantané n'existe pas ou est illisible.
func load_snapshot(snapshot_name: String) -> Dictionary:
	var rows := _select("SELECT data FROM snapshots WHERE name = ?;", [snapshot_name], ["data"])
	if rows.is_empty() or not (rows[0]["data"] is Dictionary):
		return {}
	return rows[0]["data"]


func meta_get(key: String, default: Variant = null) -> Variant:
	var rows := _select("SELECT value FROM meta WHERE key = ?;", [key])
	if rows.is_empty() or rows[0]["value"] == null:
		return default
	return from_json(str(rows[0]["value"]), default)


## Valeur JSON quelconque. Les clés réservées (schema_version) sont refusées.
func meta_set(key: String, value: Variant) -> bool:
	var k := key.strip_edges()
	if k.is_empty() or k in _RESERVED_META:
		_log("warn", "clé meta refusée : « %s »" % key)
		return false
	return db.exec("INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value;", [k, to_json(value)])


# ---------------------------------------------------------------------------
# Temps
# ---------------------------------------------------------------------------

## SimClock.world_time (autoload résolu à l'exécution) ; 0 si l'horloge est absente.
static func world_now() -> float:
	var c := LumiDB._autoload("SimClock")
	if c != null:
		return float(c.get("world_time"))
	_warn_once("clock", "SimClock absent : horodatage à 0")
	return 0.0


## Jour du monde d'un instant (même définition que SimClock.day_index()).
static func day_of(t: float) -> int:
	return int(floor(t / DAY))


# ---------------------------------------------------------------------------
# JSON exact
# ---------------------------------------------------------------------------

## Encode une valeur Godot en JSON compact et relisible à l'identique par from_json().
static func to_json(v: Variant) -> String:
	return JSON.stringify(_to_safe(v), "", false, true)


## Décode un texte produit par to_json() (types d'origine restitués). Renvoie default si le
## texte est vide ou illisible.
static func from_json(text: String, default: Variant = null) -> Variant:
	if text.is_empty():
		return default
	var j := JSON.new()
	if j.parse(text) != OK:
		_log("warn", "JSON illisible (%s, ligne %d)" % [j.get_error_message(), j.get_error_line()])
		return default
	var toks := _int_tokens(text)
	var cur := [0]
	var out: Variant = _from_safe(j.data, toks, cur)
	if not toks.is_empty() and cur[0] != toks.size():
		out = _from_safe(j.data, PackedStringArray(), [0])  # texte étranger : nombres laissés en float
	return out


static func _to_safe(v: Variant) -> Variant:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return v
		TYPE_FLOAT:
			if is_finite(v):
				return v
			_warn_once("nan", "valeur non finie (NaN ou infini) remplacée par null dans le JSON")
			return null
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(v)
		TYPE_ARRAY:
			var src: Array = v
			var out := []
			out.resize(src.size())
			for i in src.size():
				out[i] = _to_safe(src[i])
			return out
		TYPE_DICTIONARY:
			return _dict_to_safe(v)
		TYPE_PACKED_BYTE_ARRAY:
			# raw_to_base64 d'un tableau vide écrit une erreur du moteur : "" est relu comme vide.
			return {"@PackedByteArray": "" if (v as PackedByteArray).is_empty() else Marshalls.raw_to_base64(v)}
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_STRING_ARRAY:
			return {"@" + type_string(typeof(v)): Array(v)}
	if typeof(v) in _NUMERIC_TYPES:
		return _numeric_to_safe(v)
	_warn_once("type_%d" % typeof(v), "type %s non sérialisable en JSON : remplacé par null" % type_string(typeof(v)))
	return null


static func _dict_to_safe(d: Dictionary) -> Dictionary:
	var plain := true
	for k in d:
		if typeof(k) != TYPE_STRING and typeof(k) != TYPE_STRING_NAME:
			plain = false
			break
	# Un dictionnaire d'une seule clé « @… » serait pris pour un type balisé : forme explicite.
	if plain and d.size() == 1 and str(d.keys()[0]).begins_with("@"):
		plain = false
	if plain:
		var out := {}
		for k in d:
			out[str(k)] = _to_safe(d[k])
		return out
	var pairs := []
	for k in d:
		pairs.append([_to_safe(k), _to_safe(d[k])])
	return {"@Dictionary": pairs}


## Vecteurs, couleurs, transformations, tableaux de flottants : composantes lues dans var_to_str
## (plus courte écriture exacte en 32 bits), donc compactes et relues à l'identique.
static func _numeric_to_safe(v: Variant) -> Variant:
	var s := var_to_str(v)
	var p := s.find("(")
	var j := JSON.new()
	if p > 0 and s.ends_with(")") and j.parse("[" + s.substr(p + 1, s.length() - p - 2) + "]") == OK:
		return {"@" + type_string(typeof(v)): j.data}
	if v is PackedFloat32Array or v is PackedFloat64Array:
		var arr := []
		for x in v:
			arr.append(x if is_finite(x) else 0.0)
		_warn_once("nan_packed", "valeurs non finies remplacées par 0 dans un tableau de flottants")
		return {"@" + type_string(typeof(v)): arr}
	_warn_once("nan_vec", "%s non fini remplacé par null dans le JSON" % type_string(typeof(v)))
	return null


## Nombres du texte JSON dans l'ordre (hors chaînes) ; vide s'il n'y a aucun entier à restituer.
static func _int_tokens(text: String) -> PackedStringArray:
	if _num_re == null:
		_num_re = RegEx.create_from_string("\"(?:[^\"\\\\]|\\\\.)*\"|-?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?")
	var toks := PackedStringArray()
	var has_int := false
	for m in _num_re.search_all(text):
		var s := m.get_string()
		if s.unicode_at(0) == 34:  # chaîne
			continue
		toks.append(s)
		has_int = has_int or _is_int_token(s)
	return toks if has_int else PackedStringArray()


static func _is_int_token(tk: String) -> bool:
	return not (tk.contains(".") or tk.contains("e") or tk.contains("E"))


## Parcourt la valeur dans l'ordre du texte : chaque nombre consomme un jeton, ce qui permet de
## rendre leur type entier aux nombres écrits sans décimale.
static func _from_safe(v: Variant, toks: PackedStringArray, cur: Array) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			if toks.is_empty():
				return v
			var i: int = cur[0]
			cur[0] = i + 1
			return toks[i].to_int() if i < toks.size() and _is_int_token(toks[i]) else v
		TYPE_ARRAY:
			var src: Array = v
			var out := []
			out.resize(src.size())
			for i in src.size():
				out[i] = _from_safe(src[i], toks, cur)
			return out
		TYPE_DICTIONARY:
			var d: Dictionary = v
			if d.size() == 1:
				var k: Variant = d.keys()[0]
				if k is String and (k as String).begins_with("@"):
					var payload: Variant = _from_safe(d[k], toks, cur)
					var r := _decode_tag((k as String).substr(1), payload)
					return r[1] if r[0] else {k: payload}
			var out := {}
			for k in d:
				out[k] = _from_safe(d[k], toks, cur)
			return out
	return v


## [ok, valeur] pour un type balisé.
static func _decode_tag(tag: String, p: Variant) -> Array:
	match tag:
		"Dictionary":
			if not (p is Array):
				return [false, null]
			var out := {}
			for pair in p:
				if not (pair is Array and pair.size() == 2):
					return [false, null]
				out[pair[0]] = pair[1]
			return [true, out]
		"PackedByteArray":
			if not p is String:
				return [false, null]
			return [true, PackedByteArray() if p == "" else Marshalls.base64_to_raw(p)]
		"PackedStringArray":
			return [true, PackedStringArray(p)] if p is Array else [false, null]
	if not _all_numbers(p):
		return [false, null]
	var a: Array = p
	match tag:
		"PackedInt32Array":
			return [true, PackedInt32Array(a)]
		"PackedInt64Array":
			return [true, PackedInt64Array(a)]
		"PackedFloat32Array":
			return [true, PackedFloat32Array(a)]
		"PackedFloat64Array":
			return [true, PackedFloat64Array(a)]
		"PackedVector2Array":
			if a.size() % 2 == 0:
				var out := PackedVector2Array()
				for i in range(0, a.size(), 2):
					out.append(Vector2(a[i], a[i + 1]))
				return [true, out]
		"PackedVector3Array":
			if a.size() % 3 == 0:
				var out := PackedVector3Array()
				for i in range(0, a.size(), 3):
					out.append(Vector3(a[i], a[i + 1], a[i + 2]))
				return [true, out]
		"PackedVector4Array":
			if a.size() % 4 == 0:
				var out := PackedVector4Array()
				for i in range(0, a.size(), 4):
					out.append(Vector4(a[i], a[i + 1], a[i + 2], a[i + 3]))
				return [true, out]
		"PackedColorArray":
			if a.size() % 4 == 0:
				var out := PackedColorArray()
				for i in range(0, a.size(), 4):
					out.append(Color(a[i], a[i + 1], a[i + 2], a[i + 3]))
				return [true, out]
	if not _TAG_SIZES.has(tag) or a.size() != _TAG_SIZES[tag]:
		return [false, null]
	match tag:
		"Vector2": return [true, Vector2(a[0], a[1])]
		"Vector2i": return [true, Vector2i(int(a[0]), int(a[1]))]
		"Vector3": return [true, Vector3(a[0], a[1], a[2])]
		"Vector3i": return [true, Vector3i(int(a[0]), int(a[1]), int(a[2]))]
		"Vector4": return [true, Vector4(a[0], a[1], a[2], a[3])]
		"Vector4i": return [true, Vector4i(int(a[0]), int(a[1]), int(a[2]), int(a[3]))]
		"Color": return [true, Color(a[0], a[1], a[2], a[3])]
		"Quaternion": return [true, Quaternion(a[0], a[1], a[2], a[3])]
		"Rect2i": return [true, Rect2i(int(a[0]), int(a[1]), int(a[2]), int(a[3]))]
	# Rect2, Plane, AABB, Basis, Transform2D/3D, Projection : texte reconstruit à partir de
	# nombres finis et d'un nom de type de la liste blanche (aucun objet ne peut être créé).
	var parts := PackedStringArray()
	for x in a:
		parts.append(var_to_str(float(x)))
	var r: Variant = str_to_var("%s(%s)" % [tag, ", ".join(parts)])
	return [true, r] if type_string(typeof(r)) == tag else [false, null]


static func _all_numbers(p: Variant) -> bool:
	if not (p is Array):
		return false
	for x in p:
		if not (x is float or x is int):
			return false
	return true


# ---------------------------------------------------------------------------
# Interne
# ---------------------------------------------------------------------------

func _sync() -> void:
	if not _queue.is_empty():
		flush()


func _enqueue(sql: String, params: Array) -> void:
	_queue.append({"sql": sql, "params": params})
	_check_queue()


func _enqueue_upsert(table: String, key_col: String, key: String, fields: Dictionary) -> void:
	var id := "%s|%s" % [table, key]
	if _upserts.has(id):
		var op: Dictionary = _upserts[id]
		op["fields"].merge(fields, true)
		for k in fields:
			op["update"][k] = true
	else:
		var op := {"table": table, "key_col": key_col, "fields": fields.duplicate(), "update": {}}
		op["fields"][key_col] = key
		for k in fields:
			op["update"][k] = true
		_queue.append(op)
		_upserts[id] = op
	_check_queue()


func _check_queue() -> void:
	if _queue.size() < QUEUE_HARD_LIMIT or flush():
		return
	if _queue.size() >= QUEUE_HARD_LIMIT:
		var drop := _queue.size() - QUEUE_HARD_LIMIT + 1
		_queue = _queue.slice(drop)
		_upserts.clear()
		for op in _queue:
			if op.has("table"):
				_upserts["%s|%s" % [op["table"], op["fields"][op["key_col"]]]] = op
		rejected_writes += drop
		_warn_once("queue_drop", "base inutilisable : file d'écriture pleine, les plus anciennes écritures sont abandonnées")


## INSERT … ON CONFLICT DO UPDATE des seules colonnes « update ». Les noms de colonnes viennent
## toujours de ce script (jamais de l'appelant).
static func _build_upsert(table: String, key_col: String, fields: Dictionary, update: Dictionary) -> Array:
	var cols := PackedStringArray()
	var params := []
	var sets := PackedStringArray()
	for c in fields:
		cols.append(c)
		params.append(fields[c])
		if c != key_col and update.has(c):
			sets.append("%s = excluded.%s" % [c, c])
	var sql := "INSERT INTO %s (%s) VALUES (%s) ON CONFLICT (%s) DO %s;" % [
		table, ", ".join(cols), _marks(cols.size()), key_col,
		("UPDATE SET " + ", ".join(sets)) if not sets.is_empty() else "NOTHING"]
	return [sql, params]


func _select(sql: String, params: Array = [], json_cols: Array = []) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not is_open():
		return out
	_sync()
	for r in db.query(sql, params):
		var d := {}
		for k in r:
			var key := String(k)
			var v: Variant = r[k]
			if key in json_cols:
				v = from_json(v if v is String else "", null)
			d[key] = v
		out.append(d)
	return out


func _episode_rows(sql: String, params: Array) -> Array[Dictionary]:
	var rows := _select(sql, params, ["entities"])
	for r in rows:
		r["simulated"] = int(r["simulated"]) == 1
	return rows


func _concept_rows(clause: String, params: Array) -> Array[Dictionary]:
	var rows := _select("SELECT %s FROM concepts %s;" % [_CONCEPT_COLS, clause], params, ["prototype", "props_learned"])
	for r in rows:
		r["name"] = _s(r["name"])
	return rows


func _episode_fields(d: Dictionary, with_defaults: bool) -> Dictionary:
	var f := {}
	var t0 := _f(d.get("t_start", d.get("t", NAN)), NAN)
	if with_defaults or not is_nan(t0):
		f["t_start"] = t0 if not is_nan(t0) else world_now()
	if with_defaults or d.has("t_end"):
		f["t_end"] = maxf(_f(d.get("t_end", f.get("t_start", 0.0)), f.get("t_start", 0.0)), f.get("t_start", -INF))
	for k in ["place", "kind", "summary"]:
		if with_defaults or d.has(k):
			f[k] = _s(d.get(k, ""))
	if with_defaults or d.has("valence"):
		f["valence"] = clampf(_f(d.get("valence", 0.0)), -1.0, 1.0)
	for k in ["arousal", "importance"]:
		if with_defaults or d.has(k):
			f[k] = clampf(_f(d.get(k, 0.0)), 0.0, 1.0)
	if with_defaults or d.has("entities"):
		f["entities"] = to_json(d.get("entities", []))
	if with_defaults or d.has("simulated"):
		f["simulated"] = 1 if d.get("simulated", false) else 0
	return f


func _concept_value(k: String, v: Variant, now: float) -> Variant:
	match k:
		"name":
			var n := _s(v).strip_edges()
			return n if not n.is_empty() else null
		"prototype", "props_learned":
			return to_json(v)
		"count":
			return maxi(0, _i(v, 0))
		"valence":
			return clampf(_f(v), -1.0, 1.0)
	return _f(v, now)  # first_seen, last_seen


static func _marks(n: int) -> String:
	var a := PackedStringArray()
	a.resize(n)
	a.fill("?")
	return ", ".join(a)


static func _like_escape(s: String) -> String:
	return s.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


static func _t(t: float) -> float:
	return world_now() if is_nan(t) else t


static func _f(v: Variant, default: float = 0.0) -> float:
	if (v is float or v is int) and is_finite(float(v)):
		return float(v)
	return default


static func _i(v: Variant, default: int = 0) -> int:
	if v is int:
		return v
	if v is float and is_finite(v):
		return int(v)
	return default


static func _s(v: Variant, default: String = "") -> String:
	return default if v == null else str(v)


static func _vec3(v: Variant) -> Vector3:
	if v is Vector3:
		return v
	if v is Vector3i:
		return Vector3(v)
	if v is Vector2:
		return Vector3(v.x, 0.0, v.y)
	if v is Array and v.size() >= 3 and _all_numbers(v.slice(0, 3)):
		return Vector3(v[0], v[1], v[2])
	return Vector3.ZERO


static func _warn_once(key: String, msg: String) -> void:
	if not _warned.has(key):
		_warned[key] = true
		_log("warn", msg)


static func _log(level: String, msg: String) -> void:
	var l := LumiDB._autoload("Log")
	if l != null:
		l.call(level, _LOG_TAG, msg)
	elif level == "error" or level == "warn":
		printerr("[%s] %s" % [_LOG_TAG, msg])
	else:
		print("[%s] %s" % [_LOG_TAG, msg])
