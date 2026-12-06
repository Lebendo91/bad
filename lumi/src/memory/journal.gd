class_name Journal
extends RefCounted
## Journal de vie de Lumi, rédigé uniquement à partir des moments réels transmis par l'esprit.
##
## - note_moment(kind, text, importance) : une ligne courte par moment (style carnet).
##   Anti-répétition : un moment déjà noté dans la journée n'est pas recopié ; ses répétitions
##   sont comptées puis résumées (« J'ai encore joué avec la balle (3 fois). »).
##   Limitation de débit : au plus une ligne émise par minute (temps du monde) et par type.
##   Pendant la fenêtre, le moment le plus important est retenu, puis émis dès qu'elle se
##   libère (ou par flush()) avec son horodatage d'origine ; les moins importants sont omis.
## - compose_day_summary(day) : court résumé du jour (découvertes, choses apprises, émotions,
##   temps passé avec le propriétaire) construit à partir du journal, des épisodes et des
##   messages enregistrés ; rien n'est inventé.
## - Entrées hors ligne : paramètre simulated ou propriété offline → marquées « simulées ».

const RATE_WINDOW := 60.0
const MAX_SUMMARY_SENTENCES := 7

## Types de moments reconnus (des synonymes sont acceptés, voir canonical_kind()).
const KIND_DISCOVERY := "decouverte"
const KIND_LEARNED := "apprentissage"
const KIND_EMOTION := "emotion"
const KIND_OWNER := "proprietaire"
const KIND_PLAY := "jeu"
const KIND_SKILL := "competence"
const KIND_PLACE := "lieu"
const KIND_REST := "repos"
const KIND_FOOD := "repas"
const KIND_SUMMARY := "resume"
const KIND_OTHER := "moment"

const _ALIASES := {
	"decouverte": KIND_DISCOVERY, "découverte": KIND_DISCOVERY, "discovery": KIND_DISCOVERY,
	"first": KIND_DISCOVERY, "premiere_fois": KIND_DISCOVERY, "première_fois": KIND_DISCOVERY, "nouveau": KIND_DISCOVERY,
	"apprentissage": KIND_LEARNED, "appris": KIND_LEARNED, "learned": KIND_LEARNED, "learning": KIND_LEARNED,
	"emotion": KIND_EMOTION, "émotion": KIND_EMOTION, "mood": KIND_EMOTION, "humeur": KIND_EMOTION,
	"proprietaire": KIND_OWNER, "propriétaire": KIND_OWNER, "owner": KIND_OWNER, "social": KIND_OWNER, "rencontre": KIND_OWNER,
	"jeu": KIND_PLAY, "play": KIND_PLAY, "jouer": KIND_PLAY,
	"competence": KIND_SKILL, "compétence": KIND_SKILL, "skill": KIND_SKILL,
	"lieu": KIND_PLACE, "place": KIND_PLACE, "exploration": KIND_PLACE,
	"repos": KIND_REST, "sommeil": KIND_REST, "sleep": KIND_REST, "rest": KIND_REST,
	"repas": KIND_FOOD, "manger": KIND_FOOD, "food": KIND_FOOD, "eat": KIND_FOOD,
	"resume": KIND_SUMMARY, "résumé": KIND_SUMMARY, "summary": KIND_SUMMARY,
}
## Types repris en détail par le résumé du jour (les autres n'y apportent que leur première ligne).
const _SUMMARY_MAIN_KINDS := [KIND_DISCOVERY, KIND_LEARNED, KIND_SKILL, KIND_PLAY, KIND_EMOTION, KIND_OWNER]
## Premiers mots qui peuvent perdre leur majuscule en milieu de phrase.
const _DECAP_WORDS := ["je ", "j'", "j’", "il ", "elle ", "on ", "nous ", "le ", "la ", "les ", "l'", "l’",
	"un ", "une ", "des ", "mon ", "ma ", "mes ", "ce ", "cet ", "cette ", "ces ", "c'", "c’", "a ", "en ", "au ", "aux ",
	"tu ", "t'", "t’", "vous ", "ton ", "ta ", "tes "]

var store: MemoryStore
## Quand vrai (simulation hors ligne), toutes les entrées sont marquées « simulées ».
var offline := false

var _day := -1
var _last_emit := {}  # type -> instant de la dernière ligne émise
var _pending := {}    # type -> moment retenu {text, importance, t, simulated, count}
var _seen := {}       # "type|texte normalisé" -> {text, count, last_t, emitted_t, simulated}

static var _aux_re: RegEx


func _init(p_store: MemoryStore = null) -> void:
	store = p_store


## Note un moment réel. kind : voir KIND_* ; text : phrase simple (« J'ai découvert que les
## galets coulent ») ; importance 0..1 ; t = NAN : maintenant. Renvoie true si une ligne a été
## écrite immédiatement (false : fusionnée, retenue ou ignorée).
func note_moment(kind: String, text: String, importance: float = 0.5, t: float = NAN, simulated := false) -> bool:
	var line := _clean(text)
	if line.is_empty() or store == null:
		return false
	var k := canonical_kind(kind)
	var tt := MemoryStore.world_now() if is_nan(t) else t
	var sim := simulated or offline
	var day := MemoryStore.day_of(tt)
	if day != _day:
		flush()
		_day = day
		_seen.clear()
		_pending.clear()
		_last_emit.clear()
	_release_pending(tt)
	var key := "%s|%s" % [k, _norm(line)]
	if _seen.has(key):
		var s: Dictionary = _seen[key]
		s["count"] += 1
		s["last_t"] = tt
		s["simulated"] = sim
		if _window_free(k, tt) and tt - float(s["emitted_t"]) >= RATE_WINDOW:
			_emit(k, _encore(s["text"], s["count"]), tt, tt, sim)
			s["count"] = 0
			s["emitted_t"] = tt
			return true
		return false
	var p: Dictionary = _pending.get(k, {})
	if not p.is_empty() and _norm(p["text"]) == _norm(line):
		p["count"] += 1
		return false
	if _window_free(k, tt):
		_emit(k, line, tt, tt, sim)
		_seen[key] = {"text": line, "count": 0, "last_t": tt, "emitted_t": tt, "simulated": sim}
		return true
	if p.is_empty() or importance > float(p["importance"]):
		_pending[k] = {"text": line, "importance": importance, "t": tt, "simulated": sim, "count": 1}
	return false


## Écrit tout ce qui attend : moments retenus et répétitions non encore résumées (sans attendre
## la fenêtre de débit). À appeler avant une sauvegarde, à la fermeture et en fin de journée.
## Renvoie le nombre de lignes écrites.
func flush() -> int:
	var n := 0
	for k in _pending.keys():
		n += _write_pending(k, float(_pending[k]["t"]))
	for key in _seen:
		var s: Dictionary = _seen[key]
		if int(s["count"]) > 0:
			var k := str(key).get_slice("|", 0)
			_emit(k, _encore(s["text"], s["count"]), s["last_t"], s["last_t"], s["simulated"])
			s["count"] = 0
			s["emitted_t"] = s["last_t"]
			n += 1
	return n


## Court résumé du jour (jour du monde, cf. MemoryStore.day_of), en français, construit
## uniquement à partir des entrées du journal, des épisodes et des messages de ce jour.
## Chaîne vide si rien n'a été enregistré.
func compose_day_summary(day: int) -> String:
	if store == null:
		return ""
	if day == _day:
		flush()
	var t0 := day * MemoryStore.DAY
	var t1 := t0 + MemoryStore.DAY
	var by_kind := {}
	var total := 0
	var simulated := 0
	for l in store.journal_for_day(day):
		var k := canonical_kind(l["kind"])
		if k == KIND_SUMMARY:
			continue
		total += 1
		if l["simulated"]:
			simulated += 1
		if not by_kind.has(k):
			by_kind[k] = []
		by_kind[k].append(str(l["text"]))
	var episodes := store.episodes_between(t0, t1)
	var owner_seconds := 0.0
	for e in episodes:
		if _is_owner_kind(e["kind"]):
			owner_seconds += maxf(0.0, float(e["t_end"]) - float(e["t_start"]))
	var owner_msgs := 0
	for m in store.messages_between(t0, t1):
		if m["role"] == "owner":
			owner_msgs += 1

	var sentences := PackedStringArray()
	var disc: Array = by_kind.get(KIND_DISCOVERY, [])
	if not disc.is_empty():
		sentences.append(disc[0])
		if disc.size() >= 2:
			sentences.append("Puis " + _decap(disc[1]))
		if disc.size() > 2:
			sentences.append("J'ai fait encore %s." % _plural(disc.size() - 2, "autre découverte", "autres découvertes"))
	var learned: Array = by_kind.get(KIND_LEARNED, [])
	for i in mini(2, learned.size()):
		sentences.append(learned[i])
	if learned.size() > 2:
		sentences.append("Et %s." % _plural(learned.size() - 2, "autre chose apprise", "autres choses apprises"))
	var skills: Array = by_kind.get(KIND_SKILL, [])
	if not skills.is_empty():
		sentences.append(skills[-1])
	var play: Array = by_kind.get(KIND_PLAY, [])
	if not play.is_empty():
		sentences.append(play[0])
	# Humeur et temps passé avec toi concluent le résumé : leur place est réservée.
	var tail := PackedStringArray()
	var mood := _mood_sentence(by_kind.get(KIND_EMOTION, []), episodes)
	if not mood.is_empty():
		tail.append(mood)
	var owner := _owner_sentence(owner_seconds, owner_msgs, by_kind.get(KIND_OWNER, []))
	if not owner.is_empty():
		tail.append(owner)
	var budget := MAX_SUMMARY_SENTENCES - tail.size()
	if sentences.size() > budget:
		sentences = sentences.slice(0, budget)
	# Autres types (lieux, repos, repas…) : leur première ligne, dans l'ordre du jour, s'il reste de la place.
	for k in by_kind:
		if sentences.size() >= budget:
			break
		if not k in _SUMMARY_MAIN_KINDS:
			sentences.append(by_kind[k][0])
	sentences.append_array(tail)
	if sentences.is_empty():
		return ""
	sentences[0] = "Aujourd'hui, " + _decap(sentences[0])
	if simulated > 0 and simulated == total:
		sentences.insert(0, "Pendant ton absence (journée simulée) :")
	elif simulated > 0:
		sentences.append("Une partie de cette journée a été simulée pendant ton absence.")
	return " ".join(sentences)


## Écrit le résumé d'une journée terminée dans le journal (type « resume »), une seule fois par
## jour. Renvoie le résumé (celui déjà écrit s'il existe ; "" si la journée est vide).
func write_day_summary(day: int, simulated := false) -> String:
	if store == null:
		return ""
	for l in store.journal_for_day(day):
		if canonical_kind(l["kind"]) == KIND_SUMMARY:
			return l["text"]
	var s := compose_day_summary(day)
	if not s.is_empty():
		store.add_journal(s, KIND_SUMMARY, simulated or offline, (day + 1) * MemoryStore.DAY - 1.0)
	return s


## Type canonique d'un moment (synonymes français ou anglais acceptés, sinon KIND_OTHER).
static func canonical_kind(kind: String) -> String:
	var k := kind.strip_edges().to_lower()
	if _ALIASES.has(k):
		return _ALIASES[k]
	return k if not k.is_empty() else KIND_OTHER


# ---------------------------------------------------------------------------
# Interne
# ---------------------------------------------------------------------------

func _window_free(k: String, t: float) -> bool:
	return not _last_emit.has(k) or t - float(_last_emit[k]) >= RATE_WINDOW


## Émet les moments retenus dont la fenêtre de débit est libre à l'instant t.
func _release_pending(t: float) -> void:
	for k in _pending.keys():
		if _window_free(k, t):
			_write_pending(k, t)


func _write_pending(k: String, emit_t: float) -> int:
	var p: Dictionary = _pending[k]
	_pending.erase(k)
	var text: String = p["text"]
	var count := int(p["count"])
	_emit(k, text if count < 2 else _finish(_strip_end(text) + " (%d fois)" % count), p["t"], emit_t, p["simulated"])
	var key := "%s|%s" % [k, _norm(text)]
	if not _seen.has(key):
		_seen[key] = {"text": text, "count": 0, "last_t": p["t"], "emitted_t": emit_t, "simulated": p["simulated"]}
	return 1


func _emit(k: String, text: String, line_t: float, emit_t: float, sim: bool) -> void:
	store.add_journal(text, k, sim, line_t)
	_last_emit[k] = maxf(float(_last_emit.get(k, -INF)), emit_t)


func _is_owner_kind(kind: Variant) -> bool:
	return canonical_kind(str(kind)) == KIND_OWNER


## Émotion dominante : la ligne d'émotion la plus fréquente du jour ; à défaut, la tonalité
## moyenne des épisodes (valence et intensité pondérées par l'importance).
func _mood_sentence(emotions: Array, episodes: Array) -> String:
	if not emotions.is_empty():
		var counts := {}
		var best := ""
		var best_n := 0
		for e in emotions:
			var key := _norm(_strip_count(e))
			counts[key] = int(counts.get(key, 0)) + _count_in(e)
			if int(counts[key]) > best_n:
				best_n = counts[key]
				best = _finish(_strip_count(e))
		return best
	var w := 0.0
	var v := 0.0
	var a := 0.0
	for e in episodes:
		var wi := 0.25 + float(e["importance"])
		w += wi
		v += wi * float(e["valence"])
		a += wi * float(e["arousal"])
	if w <= 0.0:
		return ""
	v /= w
	a /= w
	if v > 0.3:
		return "C'était une belle journée, pleine d'entrain." if a > 0.6 else "C'était une belle journée."
	if v < -0.3:
		return "C'était une journée un peu difficile."
	return "C'était une journée agitée." if a > 0.6 else "C'était une journée tranquille."


func _owner_sentence(seconds: float, msgs: int, owner_lines: Array) -> String:
	var mins := int(round(seconds / 60.0))
	if mins >= 1 and msgs > 0:
		return "J'ai passé environ %s avec toi, et tu m'as écrit %s." % [_plural(mins, "minute", "minutes"), _plural(msgs, "fois", "fois")]
	if mins >= 1:
		return "J'ai passé environ %s avec toi." % _plural(mins, "minute", "minutes")
	if msgs > 0:
		return "Tu m'as écrit %s." % _plural(msgs, "fois", "fois")
	return owner_lines[0] if not owner_lines.is_empty() else ""


## « J'ai joué » -> « J'ai encore joué (3 fois) ». Sans auxiliaire : « … (encore 3 fois) ».
static func _encore(text: String, count: int) -> String:
	if _aux_re == null:
		_aux_re = RegEx.create_from_string("(?i)(^|[\\s'’])(ai|as|a|avons|avez|ont|suis|es|est|sommes|êtes|sont)(?=\\s)")
	var base := _strip_end(text)
	var m := _aux_re.search(base)
	if base.to_lower().contains("encore") or m == null:
		return _finish(base + (" (encore)" if count < 2 else " (encore %d fois)" % count))
	var out := base.substr(0, m.get_end(2)) + " encore" + base.substr(m.get_end(2))
	return _finish(out + (" (%d fois)" % count if count >= 2 else ""))


## Nettoie une phrase : espaces, majuscule initiale, ponctuation finale.
static func _clean(text: String) -> String:
	var s := text.strip_edges().replace("\n", " ").replace("\t", " ")
	while s.contains("  "):
		s = s.replace("  ", " ")
	return _finish(s) if not s.is_empty() else ""


static func _finish(s: String) -> String:
	if s.is_empty():
		return s
	var out := s.substr(0, 1).to_upper() + s.substr(1)
	if not (out.ends_with(".") or out.ends_with("!") or out.ends_with("?") or out.ends_with("…")):
		out += "."
	return out


static func _strip_end(s: String) -> String:
	var out := s.strip_edges()
	while not out.is_empty() and out[-1] in [".", "!", "?", "…", " "]:
		out = out.left(-1)
	return out


## Clé de comparaison : minuscules, sans ponctuation finale ni espaces multiples.
static func _norm(s: String) -> String:
	return _strip_end(s).to_lower()


static func _strip_count(s: String) -> String:
	var re := RegEx.create_from_string("\\s*\\((?:encore\\s*)?(\\d+)?\\s*fois\\)|\\s*\\(encore\\)")
	return re.sub(_strip_end(s), "", true)


## Nombre d'occurrences représentées par une ligne (« (3 fois) » -> 3, sinon 1).
static func _count_in(s: String) -> int:
	var re := RegEx.create_from_string("\\((?:encore\\s*)?(\\d+)\\s*fois\\)")
	var m := re.search(s)
	return int(m.get_string(1)) if m != null else 1


static func _decap(s: String) -> String:
	var lower := s.to_lower()
	for w in _DECAP_WORDS:
		if lower.begins_with(w):
			return s.substr(0, 1).to_lower() + s.substr(1)
	return s


static func _plural(n: int, one: String, many: String) -> String:
	return "%d %s" % [n, one if n <= 1 else many]
