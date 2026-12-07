class_name Language
extends RefCounted
## Langage qui grandit : lexique de Lumi et niveau de parole (0 à 4).
##
## Lexique = mots de base (premiers mots d'un tout-petit, BASE_WORDS + FUNCTION_WORDS +
## IRREGULAR) + mots entendus du propriétaire (connus après HEARD_TO_KNOW occurrences, dans des
## messages différents) + noms enseignés, prénom du propriétaire, noms de concepts et de lieux
## appris par l'esprit (connus tout de suite). Comparaison par racine (stem) : minuscules, sans
## accents, terminaisons françaises courantes retirées (« mangeons », « mangé » -> « mang »).
##
## Niveau : le plus haut L tel que mots appris (hors base) >= LEVEL_WORDS[L] et échanges >=
## LEVEL_EXCHANGES[L]. 0 babil (1-2 mots), 1 mots juxtaposés (<= 4), 2 petites phrases sans
## subordonnée (<= 6), 3 phrases simples (<= 12), 4 bavard mais bref (<= 20).
##
## Avec le modèle : prompt_section() donne le style et les mots permis ; check_reply() coupe la
## longueur et refuse une réponse qui contient trop de mots inconnus. Sans modèle : simplify().
## Persistance : to_dict()/from_dict(), instantané SNAPSHOT_NAME du MemoryStore (save_to/load_from).

const FORMAT := "lumi.language"
const VERSION := 1
const SNAPSHOT_NAME := "language"
const MAX_LEVEL := 4
## Lumi sait parler dès le premier jour (niveau 3 : phrases simples) ; ce qui grandit, c'est son
## monde et son vocabulaire de choses, pas sa grammaire. Les niveaux 0-2 restent pour les tests.
const FLOOR_LEVEL := 3
var floor_level := FLOOR_LEVEL   ## réglable (tests, outil d'évaluation)
const HEARD_TO_KNOW := 2
## Seuils des niveaux 0..4 : un premier progrès dès les premiers échanges, puis sur des semaines.
const LEVEL_WORDS := [0, 6, 30, 100, 250]
const LEVEL_EXCHANGES := [0, 5, 40, 250, 1000]
const MAX_WORDS := [2, 4, 6, 12, 20]
const MAX_UNKNOWN := [0.0, 0.1, 0.15, 0.2, 0.25]   ## proportion de mots inconnus tolérée
const MAX_TOKENS := [12, 18, 26, 45, 70]
const PROMPT_WORDS := 150
const MAX_HEARD := 1500
const MAX_WORD_CHARS := 24
const LEVEL_NAMES := ["babille", "dit des mots", "fait de petites phrases", "fait des phrases simples", "parle volontiers"]
const STYLE := [
	"Tu commences à peine à parler : réponds par UN ou DEUX mots seulement, comme un bébé : un nom, un verbe à l'infinitif ou une exclamation, sans « je » (par exemple « Coucou ! », « Fleur ! », « Jouer ? », « Oui, faim ! »). Jamais de phrase.",
	"Tu parles comme un tout-petit : au plus QUATRE mots mis bout à bout, sans phrase complète (par exemple « Moi content ! » ou « Jouer, encore ? »).",
	"Tu fais de toutes petites phrases simples : au plus SIX mots en tout, sans « qui », « que », « parce que » ni deuxième proposition.",
	"Tu fais des phrases simples et courtes : au plus DOUZE mots en tout.",
	"Tu parles volontiers mais brièvement : au plus VINGT mots en tout, avec des phrases simples.",
]

## Mots grammaticaux (formes exactes, sans accents) : toujours connus, retirés au babil.
const FUNCTION_WORDS := ["je", "j", "tu", "t", "il", "elle", "on", "nous", "vous", "ils", "elles",
	"me", "m", "te", "se", "s", "moi", "toi", "lui", "le", "la", "l", "les", "un", "une", "des",
	"du", "de", "d", "a", "au", "aux", "et", "ou", "mais", "ne", "n", "ce", "c", "ca", "cet",
	"cette", "ces", "mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses", "qui", "que", "qu",
	"y", "en", "avec", "dans", "sur", "sous", "pour", "par", "tout", "toute", "tous", "tres",
	"plus", "bien", "aussi", "ici", "si", "comme", "quand", "est", "es", "suis", "sont", "ai",
	"as", "ont", "avons", "etait"]
## Petits mots porteurs de sens gardés même au babil.
const KEEP_SMALL := ["pas", "non", "oui", "moi", "toi", "encore", "ici", "plus"]
## Formes verbales irrégulières courantes (connues d'emblée, formes exactes).
const IRREGULAR := ["pas", "non", "oui", "va", "vais", "vas", "vont", "veux", "veut", "peux",
	"peut", "fais", "fait", "dis", "dit", "sais", "sait", "vois", "voit", "vu", "viens", "vient",
	"dors", "dort", "bois", "boit", "mets", "met", "pris", "fini", "parti", "tombe", "allez",
	"allons", "faut", "ok"]
## Premiers mots d'un tout-petit (≈ 120, avec les précédents).
const BASE_WORDS := ["lumi", "bonjour", "salut", "coucou", "merci", "bravo", "pardon", "bisou",
	"câlin", "dodo", "revoir", "dormir", "manger", "boire", "jouer", "regarder", "venir", "aller",
	"sauter", "courir", "tomber", "chercher", "trouver", "prendre", "donner", "aimer", "vouloir",
	"faire", "dire", "voir", "savoir", "écouter", "attendre", "monter", "ouvrir", "toucher",
	"sentir", "chanter", "rire", "pleurer", "marcher", "cacher", "partir", "rester", "avoir",
	"être", "aider", "eau", "fleur", "arbre", "caillou", "pierre", "herbe", "soleil", "lune",
	"étoile", "nuit", "jour", "pluie", "vent", "nid", "oiseau", "bête", "lumière", "rouge", "bleu",
	"vert", "jaune", "noir", "blanc", "faim", "soif", "peur", "mal", "bobo", "chaud", "froid",
	"gros", "petit", "grand", "joli", "beau", "bon", "doux", "sale", "content", "triste",
	"fatigué", "gentil", "méchant", "rigolo", "fort", "tête", "pied", "oeil", "yeux", "nez",
	"bouche", "ventre", "encore", "là", "bas", "haut", "dedans", "dehors", "vite", "maintenant",
	"après", "ami", "nom", "mot", "jeu", "truc", "quoi", "où", "rien", "voilà", "miam", "beurk",
	"oups", "aïe", "youpi", "chut", "hop", "oh", "ah", "près", "loin", "beaucoup"]
const SUFFIXES := ["issements", "issement", "ements", "ement", "eraient", "erions", "erons",
	"eront", "erait", "erais", "aient", "entes", "ions", "ents", "ente", "iez", "ons", "ent",
	"ais", "ait", "ant", "ees", "es", "ee", "er", "ez"]
const BABBLE := ["Mmh ?", "Oh !", "Ah ?", "Hihi !"]
## Mots qui ne terminent pas une réponse coupée.
const DANGLING := ["et", "ou", "mais", "de", "d", "du", "des", "le", "la", "l", "les", "un", "une",
	"a", "au", "aux", "pour", "avec", "dans", "sur", "que", "qu", "qui", "je", "j", "tu", "il",
	"elle", "on", "me", "m", "te", "t", "se", "s", "ne", "n", "en", "mon", "ma", "ton", "ta", "son",
	"sa", "ce", "c", "cette", "parce", "car", "si", "quand", "tres", "plus"]

var known := {}            ## racine -> {w: forme écrite, src: heard|taught|owner|concept|place|word, x: échange}
var heard := {}            ## racine -> {w, n, x}  (mots entendus pas encore connus)
var exchanges := 0
var level_override := -1   ## réglage (tests, outil d'évaluation) : force le niveau si >= 0
var reached := 0           ## plus haut niveau atteint (passage de niveau)
var dirty := false

static var _base := {}     ## racine -> forme, calculé une fois


# --- Lexique ----------------------------------------------------------------------------------

## Racine d'un mot : minuscules sans accents, terminaisons courantes retirées.
static func stem(word: String) -> String:
	var w := DialogueUtil.fold(word.strip_edges())
	if w in FUNCTION_WORDS or w in IRREGULAR:
		return w
	var cut := false
	for suf in SUFFIXES:
		if w.ends_with(suf) and w.length() - suf.length() >= 3:
			w = w.left(w.length() - suf.length())
			cut = true
			break
	if not cut and w.length() > 3 and (w.ends_with("s") or w.ends_with("x")):
		w = w.left(-1)
	if w.length() > 3 and w.ends_with("e"):
		w = w.left(-1)
	return w


static func base_stems() -> Dictionary:
	if _base.is_empty():
		for w in BASE_WORDS:
			_base[stem(w)] = w
	return _base


static func is_function_word(word: String) -> bool:
	return DialogueUtil.fold(word) in FUNCTION_WORDS


## Mots d'un texte : [{f: forme normalisée, w: forme écrite, s, e}] (sans ponctuation ni nombres).
static func words_of(text: String) -> Array:
	var out: Array = []
	for t in Nlu.tokenize(text):
		var f := str(t["t"])
		if f.begins_with("|") or f.is_valid_int() or f.length() > MAX_WORD_CHARS:
			continue
		out.append({"f": f, "w": text.substr(int(t["s"]), int(t["e"]) - int(t["s"])), "s": int(t["s"]), "e": int(t["e"])})
	return out


func knows(word: String) -> bool:
	var f := DialogueUtil.fold(word)
	if f in FUNCTION_WORDS or f in IRREGULAR:
		return true
	var s := stem(f)
	return base_stems().has(s) or known.has(s)


## Apprend un mot tout de suite. Renvoie vrai s'il était inconnu.
func learn(word: String, src := "heard") -> bool:
	var w := word.strip_edges()
	if w == "" or w.length() > MAX_WORD_CHARS or knows(w):
		return false
	var s := stem(w)
	if s.length() < 2:
		return false
	known[s] = {"w": w if src in ["owner", "concept", "place"] else w.to_lower(), "src": src, "x": exchanges}
	heard.erase(s)
	dirty = true
	return true


## Apprend tous les mots porteurs de sens d'un nom (« pomme de pin » -> pomme, pin).
func learn_phrase(phrase: String, src: String) -> Array[String]:
	var out: Array[String] = []
	for wd in words_of(phrase):
		if not is_function_word(str(wd["f"])) and learn(str(wd["w"]), src):
			out.append(str(wd["w"]))
	return out


## Nombre de mots appris (hors mots de base).
func learned_count() -> int:
	return known.size()


## Nombre total de mots connus (base comprise).
func known_count() -> int:
	return base_stems().size() + FUNCTION_WORDS.size() + IRREGULAR.size() + known.size()


## Un message du propriétaire, une fois compris. Renvoie {new_words: [...], level_up: niveau ou -1}.
func hear(text: String, nlu: Dictionary = {}) -> Dictionary:
	exchanges += 1
	dirty = true
	var new_words: Array[String] = []
	var it := str(nlu.get("intent", ""))
	var sl: Dictionary = nlu.get("slots", {})
	# Noms enseignés, mot expliqué et prénom : connus tout de suite.
	var taught := ""
	var src := "taught"
	match it:
		"teach_name", "teach_place":
			taught = str(sl.get("name", nlu.get("name", "")))
		"teach_word":
			taught = str(sl.get("word", ""))
			src = "word"
		"owner_name":
			taught = str(sl.get("name", nlu.get("name", "")))
			src = "owner"
	if taught != "":
		var got := learn_phrase(taught, src)
		if it in ["teach_place", "teach_word"]:
			new_words.append_array(got)
	# Mots entendus : connus à la HEARD_TO_KNOW-ième occurrence (une fois par message).
	var seen := {}
	for wd in words_of(text):
		var f := str(wd["f"])
		if f.length() < 2 or knows(f):
			continue
		var s := stem(f)
		if seen.has(s) or s.length() < 2:
			continue
		seen[s] = true
		var h: Dictionary = heard.get(s, {"w": str(wd["w"]).to_lower(), "n": 0, "x": exchanges})
		h["n"] = int(h["n"]) + 1
		h["x"] = exchanges
		heard[s] = h
		if int(h["n"]) >= HEARD_TO_KNOW and learn(str(h["w"]), "heard"):
			new_words.append(str(h["w"]))
	_prune_heard()
	return {"new_words": new_words, "level_up": _check_level()}


## Noms appris par l'esprit (concepts, prénom du propriétaire, lieu actuel) : connus tout de suite.
func sync_from_snapshot(snap: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var names: Variant = snap.get("known_names", [])
	if names is Array:
		for n in names:
			out.append_array(learn_phrase(str(n), "concept"))
	var owner := SnapshotView.owner_name(snap)
	if owner != "":
		out.append_array(learn_phrase(owner, "owner"))
	return out


func _prune_heard() -> void:
	if heard.size() <= MAX_HEARD:
		return
	# On oublie d'abord les mots entendus une seule fois, les plus anciens.
	var keys := heard.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		var ha: Dictionary = heard[a]
		var hb: Dictionary = heard[b]
		if int(ha["n"]) != int(hb["n"]):
			return int(ha["n"]) < int(hb["n"])
		return int(ha["x"]) < int(hb["x"]))
	for i in keys.size() - MAX_HEARD:
		heard.erase(keys[i])


# --- Niveau -----------------------------------------------------------------------------------

func compute_level() -> int:
	var lvl := 0
	for l in range(1, MAX_LEVEL + 1):
		if known.size() >= int(LEVEL_WORDS[l]) and exchanges >= int(LEVEL_EXCHANGES[l]):
			lvl = l
	return lvl


func level() -> int:
	if level_override >= 0:
		return clampi(level_override, 0, MAX_LEVEL)
	return maxi(floor_level, maxi(reached, compute_level()))


func _check_level() -> int:
	var l := compute_level()
	if l > reached:
		reached = l
		dirty = true
		return l
	return -1


func max_tokens(cap: int) -> int:
	return mini(cap, int(MAX_TOKENS[level()]))


## Progrès vers le niveau suivant (0..1), pour le carnet.
func progress() -> float:
	var l := level()
	if l >= MAX_LEVEL:
		return 1.0
	var fw := float(known.size()) / maxf(1.0, float(LEVEL_WORDS[l + 1]))
	var fx := float(exchanges) / maxf(1.0, float(LEVEL_EXCHANGES[l + 1]))
	return clampf(minf(fw, fx), 0.0, 1.0)


# --- Avec le modèle -----------------------------------------------------------------------------

## Mots permis pour le prompt : les mots grammaticaux, puis les plus pertinents pour le contexte
## (message courant, état de Lumi, noms appris, mots récents et fréquents). Au plus n.
func allowed_words(text: String, snap: Dictionary = {}, n := PROMPT_WORDS) -> Array[String]:
	var msg := {}
	for wd in words_of(text):
		msg[stem(str(wd["f"]))] = true
	var ctx := {}
	for wd in words_of(_snapshot_text(snap)):
		ctx[stem(str(wd["f"]))] = true
	var scored: Array = []
	var base := base_stems()
	for s in base:
		scored.append([_score(s, msg, ctx, 0.0, -1000), str(base[s])])
	for s in known:
		var k: Dictionary = known[s]
		var bonus := 3.0 if str(k["src"]) != "heard" else 0.0
		scored.append([_score(s, msg, ctx, bonus, int(k["x"])), str(k["w"])])
	scored.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	var out: Array[String] = []
	for w in ["je", "tu", "moi", "toi", "le", "la", "un", "une", "de", "et", "est", "suis", "pas", "non", "oui", "ça", "là", "veux", "va"]:
		out.append(w)
	for e in scored:
		if out.size() >= n:
			break
		if not str(e[1]) in out:
			out.append(str(e[1]))
	return out


func _score(s: String, msg: Dictionary, ctx: Dictionary, bonus: float, x: int) -> float:
	var v := bonus
	if msg.has(s):
		v += 10.0
	if ctx.has(s):
		v += 5.0
	if x > -1000:
		v += 2.0 / (1.0 + float(exchanges - x) / 20.0)
	return v


static func _snapshot_text(snap: Dictionary) -> String:
	var parts: Array[String] = [SnapshotView.activity(snap), SnapshotView.place(snap), SnapshotView.feeling_phrase(snap)]
	parts.append_array(SnapshotView.known_names(snap))
	parts.append_array(SnapshotView.recent_events(snap, 3))
	parts.append_array(SnapshotView.need_phrases(snap, true))
	return " ".join(parts)


## Section « langage » du prompt de réponse (voir PromptBuilder.build, extra.language).
func prompt_section(text: String, snap: Dictionary = {}, strict := false, avoid: Array = []) -> Dictionary:
	var l := level()
	return {"level": l, "style": STYLE[l], "max_words": MAX_WORDS[l], "words": allowed_words(text, snap),
		"strict": strict, "avoid": avoid.slice(0, 8)}


## Contrôle d'une réponse du modèle (déjà nettoyée) : longueur coupée proprement, puis proportion
## de mots inconnus (hors mots que le propriétaire vient d'écrire). {ok, text, unknown, ratio}.
func check_reply(text: String, owner_text := "") -> Dictionary:
	var l := level()
	var t := fit_length(text, int(MAX_WORDS[l]))
	var echo := {}
	for wd in words_of(owner_text):
		echo[stem(str(wd["f"]))] = true
	var words := words_of(t)
	var unknown: Array[String] = []
	for wd in words:
		var f := str(wd["f"])
		if not knows(f) and not echo.has(stem(f)) and not str(wd["w"]).to_lower() in unknown:
			unknown.append(str(wd["w"]).to_lower())
	var bad := 0
	for wd in words:
		if str(wd["w"]).to_lower() in unknown:
			bad += 1
	var ratio := float(bad) / maxf(1.0, float(words.size()))
	# Au niveau « parle déjà » les mots courants sont libres : seule l'invention d'un monde est évitée
	# par les consignes d'honnêteté du prompt, pas par le lexique.
	var free := l >= FLOOR_LEVEL and level_override < 0 and floor_level >= FLOOR_LEVEL
	return {"ok": words.size() > 0 and (free or ratio <= float(MAX_UNKNOWN[l]) + 0.0001), "text": t,
		"unknown": unknown, "ratio": snappedf(ratio, 0.01)}


## Garde des phrases entières tant que le total tient en max_words ; sinon coupe la première
## phrase (à la dernière virgule si possible) sans finir sur un mot outil, et ferme la phrase.
static func fit_length(text: String, max_words: int) -> String:
	var t := text.strip_edges()
	if count_words(t) <= max_words:
		return t
	var sentences := split_sentences(t)
	var out := ""
	for s in sentences:
		if count_words((out + " " + s).strip_edges()) > max_words:
			break
		out = (out + " " + s).strip_edges()
	if out != "":
		return out
	var parts := str(sentences[0]).split(" ", false)
	var kept: Array[String] = []
	for p in parts:
		if count_words(" ".join(kept + [p])) > max_words:
			break
		kept.append(p)
	var comma := -1
	for i in kept.size():
		if kept[i].ends_with(","):
			comma = i
	if comma >= 0 and comma + 1 >= maxi(1, max_words / 2):
		kept = kept.slice(0, comma + 1)
	while kept.size() > 1 and (DialogueUtil.fold(kept[-1].rstrip(",;:")) in DANGLING or kept[-1].ends_with("'") or kept[-1].ends_with("’")):
		kept.pop_back()
	var res := " ".join(kept).rstrip(",;: ")
	if res != "" and not res[-1] in ".!?…":
		res += "."
	return res


static func count_words(t: String) -> int:
	var n := 0
	for p in t.split(" ", false):
		for ch in p:
			if ch.to_lower() != ch.to_upper() or ch.is_valid_int():
				n += 1
				break
	return n


static func split_sentences(t: String) -> Array[String]:
	var out: Array[String] = []
	var cur := ""
	for i in t.length():
		cur += t[i]
		if t[i] in ".!?…" and (i + 1 >= t.length() or t[i + 1] == " "):
			out.append(cur.strip_edges())
			cur = ""
	if cur.strip_edges() != "":
		out.append(cur.strip_edges())
	return out


# --- Sans le modèle -------------------------------------------------------------------------------

## Ramène une réplique (repli) au niveau de langage : mots connus seulement aux niveaux 0-2,
## mots juxtaposés aux niveaux 0-1, sans subordonnée au niveau 2, longueur bornée partout.
func simplify(text: String, lvl := -1) -> String:
	var l := level() if lvl < 0 else clampi(lvl, 0, MAX_LEVEL)
	var t := text.strip_edges()
	if t == "":
		return t
	if l >= 3:
		return fit_length(t, int(MAX_WORDS[l]))
	var first := split_sentences(t)[0]
	var end := "?" if first.ends_with("?") else ("!" if first.ends_with("!") or l == 0 else ".")
	if l == 2:
		var s := _best_clause(first)
		if count_words(s) >= 2:
			s = fit_length(s, int(MAX_WORDS[2]))
			if not s[-1] in ".!?…":
				s += " " + end if end != "." else "."
			return DialogueUtil.capitalize_first(s)
	# Niveaux 0 et 1 (et niveau 2 trop appauvri) : mots porteurs de sens, bout à bout.
	var picked: Array[String] = []
	var max_n := int(MAX_WORDS[l])
	for wd in words_of(t):
		var f := str(wd["f"])
		if (is_function_word(f) and not f in KEEP_SMALL) or not knows(f):
			continue
		var w := str(wd["w"])
		if not w in picked:
			picked.append(w)
		if picked.size() >= max_n:
			break
	if picked.is_empty():
		return BABBLE[absi(hash(t)) % BABBLE.size()]
	var phrase := " ".join(picked)
	if not _has_proper(picked):
		phrase = phrase.to_lower()
	return DialogueUtil.capitalize_first(phrase) + ("." if end == "." else " " + end)


static func _has_proper(words: Array[String]) -> bool:
	for w in words:
		if w.length() > 1 and w[0] != w[0].to_lower():
			return true
	return false


const CLAUSE_CUTS := [" qui ", " que ", " qu'", " parce ", " quand ", " si ", " car ", " mais ", " alors ", ", ", " : ", " ; "]


## Propositions d'une phrase : coupées avant « qui », « que », « parce que », « quand »… et aux
## virgules (on ne garde que le début de chaque morceau, jamais la subordonnée elle-même).
static func clauses(s: String) -> Array[String]:
	var low := " " + DialogueUtil.fold(s) + " "
	var cuts: Array[int] = [0]
	for m in CLAUSE_CUTS:
		var i := low.find(m)
		while i >= 0:
			if i > 2:
				cuts.append(i)
			i = low.find(m, i + 1)
	cuts.sort()
	var out: Array[String] = []
	for k in cuts.size():
		var a := cuts[k]
		var b := cuts[k + 1] if k + 1 < cuts.size() else s.length()
		var part := s.substr(a, b - a).strip_edges().lstrip(",;:").strip_edges().rstrip(",;:.!?… ")
		var pf := DialogueUtil.fold(part)
		if part != "" and not (pf.begins_with("qui ") or pf.begins_with("que ") or pf.begins_with("qu'") or pf.begins_with("parce ")):
			out.append(part)
	return out


## Proposition (sans mots inconnus) qui garde le plus de mots porteurs de sens.
func _best_clause(s: String) -> String:
	var best := ""
	var best_n := -1
	for c in clauses(s):
		var d := _drop_unknown(c)
		var n := 0
		for wd in words_of(d):
			if not is_function_word(str(wd["f"])):
				n += 1
		if n > best_n and count_words(d) >= 2:
			best = d
			best_n = n
	return best


## Retire les mots inconnus (et l'article qui les précède).
func _drop_unknown(s: String) -> String:
	var ws := words_of(s)
	var out := s
	for i in range(ws.size() - 1, -1, -1):
		var wd: Dictionary = ws[i]
		if knows(str(wd["f"])):
			continue
		var a := int(wd["s"])
		var b := int(wd["e"])
		if i > 0 and str(ws[i - 1]["f"]) in Nlu.ARTICLES + ["mon", "ma", "mes", "ton", "ta", "tes", "ce", "cette", "ces", "de", "d"]:
			a = int(ws[i - 1]["s"])
		out = out.left(a) + out.substr(b)
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.replace(" ,", ",").replace(" .", ".").replace(" !", " !").strip_edges()


# --- Persistance ------------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return {"format": FORMAT, "version": VERSION, "known": known.duplicate(true), "heard": heard.duplicate(true),
		"exchanges": exchanges, "reached": reached}


func from_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	known.clear()
	heard.clear()
	for src_dst in [[d.get("known"), known], [d.get("heard"), heard]]:
		if not src_dst[0] is Dictionary:
			continue
		for k in src_dst[0]:
			var v: Variant = src_dst[0][k]
			if v is Dictionary and str(k).length() <= MAX_WORD_CHARS:
				src_dst[1][str(k)] = v
	exchanges = maxi(0, int(d.get("exchanges", 0)))
	reached = clampi(int(d.get("reached", 0)), 0, MAX_LEVEL)
	dirty = false
	return true


## Écrit l'instantané si quelque chose a changé (store : MemoryStore ou tout objet qui a save_snapshot).
func save_to(store: Object) -> bool:
	if not dirty or store == null or not is_instance_valid(store) or not store.has_method("save_snapshot"):
		return false
	if store.has_method("is_open") and not store.call("is_open"):
		return false
	var ok := bool(store.call("save_snapshot", SNAPSHOT_NAME, to_dict()))
	if ok:
		dirty = false
	return ok


func load_from(store: Object) -> bool:
	if store == null or not is_instance_valid(store) or not store.has_method("load_snapshot"):
		return false
	if store.has_method("is_open") and not store.call("is_open"):
		return false
	var d: Variant = store.call("load_snapshot", SNAPSHOT_NAME)
	return d is Dictionary and not (d as Dictionary).is_empty() and from_dict(d)
