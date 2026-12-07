class_name Nlu
extends RefCounted
## Compréhension déterministe des messages du propriétaire (français).
##
## Insensible à la casse et aux accents ; aucune dépendance au modèle de langage.
## parse(text) renvoie :
##   intent: String       intention principale (voir INTENTS)
##   intents: Array       toutes les intentions reconnues, de la plus prioritaire à la moins
##   slots: Dictionary    « name » (teach_name : nom de l'objet ; owner_name : prénom),
##                        « article » (teach_name : un, une, le, la, l…), « qword » (question)
##   name: String         raccourci de slots.name ("" sinon)
##   sentiment: float     −1 (négatif) .. 1 (positif)
##   is_question: bool, confidence: float, normalized: String, keywords: Array[String]

const INTENTS := ["greeting", "farewell", "how_are_you", "whats_up", "teach_name", "owner_name",
	"come_here", "go_place", "approach", "jump", "eat", "look", "praise", "scold", "memory_question", "sleep", "play", "affection",
	"question", "unknown"]

## Ordre de priorité de l'intention principale (les requêtes et les noms d'abord).
const PRIORITY := ["owner_name", "teach_name", "play", "come_here", "sleep", "go_place", "approach", "jump", "eat", "look",
	"memory_question", "how_are_you", "whats_up", "scold", "praise", "affection", "farewell",
	"greeting"]

const BOUNDARY := ".,!?;:…()[]{}«»\"“”\n"

const GREETING := ["bonjour", "salut", "coucou", "hello", "bonsoir", "kikou", "rebonjour",
	"bjr", "slt", "bon matin", "me revoila", "me voila", "je suis de retour", "je suis rentre",
	"je suis rentree", "hola"]
const GREETING_START := ["yo", "cc", "hi", "re", "hey", "bonjour"]
const FAREWELL := ["au revoir", "a bientot", "a demain", "a plus tard", "a tout a l heure",
	"a toute", "bonne nuit", "bonne journee", "bonne soiree", "bye", "ciao", "tchao", "adieu",
	"je m en vais", "je pars", "je dois partir", "je dois y aller", "je vais y aller", "je file",
	"a la prochaine", "je te laisse", "je vais me coucher", "je vais dormir"]
const HOW_ARE_YOU := ["comment ca va", "comment vas tu", "comment tu vas", "comment allez vous",
	"tu vas bien", "vas tu bien", "comment te sens tu", "comment tu te sens", "tu te sens bien",
	"la forme", "en forme", "ca roule", "bien dormi", "tu vas comment", "comment va lumi",
	"tout va bien", "tu te sens comment"]
const WHATS_UP := ["quoi de neuf", "quoi de beau", "quoi de nouveau", "tu fais quoi", "que fais tu",
	"qu est ce que tu fais", "tu fabriques quoi", "qu est ce que tu fabriques", "tu es ou",
	"ou es tu", "t es ou", "tu regardes quoi", "qu est ce que tu regardes", "raconte moi",
	"raconte", "tu as fait quoi", "qu as tu fait", "qu est ce que tu as fait", "ta journee",
	"tu t amuses", "a quoi tu joues", "tu joues a quoi", "qu est ce qui se passe", "tu es occupe"]
const COME := ["viens ici", "viens la", "viens voir", "viens vers moi", "viens me voir",
	"viens par ici", "approche toi", "rapproche toi", "par ici", "suis moi", "ramene toi",
	"viens pres de moi", "reviens ici", "approche ici", "venez ici"]
const LOOK := ["jette un oeil", "jette un coup d oeil", "tu vois ca", "vise ca", "la bas",
	"regarde ca", "regarde moi", "regarde par la"]
const LOOK_WORDS := ["regarde", "regardez", "observe", "observez", "admire", "admirez"]
const PRONOUNS_BEFORE_VERB := ["je", "j", "il", "elle", "on", "ca", "qui", "me", "te", "se", "m",
	"t", "s", "ne", "n", "tu", "nous", "vous", "ils", "elles"]
const PRAISE := ["bravo", "bien joue", "genial", "excellent", "formidable", "magnifique",
	"felicitations", "felicitation", "chapeau", "bon travail", "beau travail", "bon boulot",
	"bien vu", "tu es doue", "t es doue", "tu es fort", "t es fort", "trop fort",
	"tu es intelligent", "t es intelligent", "tu es malin", "t es malin", "tu es brillant",
	"impressionnant", "parfait", "c est bien", "c est tres bien", "c est beau", "tu as reussi",
	"t as reussi", "tu es le meilleur", "t es le meilleur", "champion", "waouh", "wow", "ouah",
	"youpi", "c est super", "c est genial", "incroyable", "fier de toi", "fiere de toi",
	"tu apprends vite", "tu progresses", "tu es sage", "bien fait"]
const SCOLD := ["arrete ca", "stop", "non non", "pas ca", "ne fais pas ca", "fais pas ca",
	"c est mal", "c est pas bien", "ce n est pas bien", "vilain", "vilaine", "mechant", "mechante",
	"interdit", "ca suffit", "laisse ca", "lache ca", "pose ca", "tais toi", "idiot", "idiote",
	"stupide", "tu es bete", "t es bete", "tu es nul", "t es nul", "honte", "pas sage", "sois sage",
	"ne touche pas", "touche pas", "ne mange pas", "mange pas", "c est pas gentil",
	"ce n est pas gentil", "pas gentil", "tu m enerves", "j ai dit non"]
const MEMORY := ["tu te souviens", "te souviens tu", "tu t en souviens", "tu te rappelles",
	"te rappelles tu", "tu te rappelle", "souviens toi", "rappelle toi", "tu as oublie",
	"as tu oublie", "t as oublie", "la derniere fois", "l autre jour", "avant hier",
	"qu as tu appris", "tu as appris", "qu est ce que tu as appris", "qu as tu decouvert",
	"tu as decouvert", "qu est ce que tu as decouvert", "tu connais", "connais tu",
	"tu reconnais", "reconnais tu", "ta memoire", "tes souvenirs", "un souvenir"]
const MEMORY_TIME := ["hier", "ce matin", "cette nuit", "tout a l heure", "la semaine derniere"]
const SLEEP := ["va dormir", "va te coucher", "va au lit", "au lit", "dodo", "faut dormir",
	"temps de dormir", "heure de dormir", "il est tard", "repose toi", "fais une sieste",
	"fais la sieste", "sieste", "va te reposer", "couche toi", "tu devrais dormir",
	"tu devrais te reposer", "endors toi", "tu dois dormir", "dors bien"]
const PLAY := ["on joue", "jouons", "tu veux jouer", "veux tu jouer", "viens jouer",
	"joue avec moi", "jouer avec moi", "on fait un jeu", "un jeu", "a toi de jouer", "cache cache",
	"chat perche", "on s amuse", "amuse toi", "amusons nous", "on va jouer", "allons jouer",
	"tu joues avec moi"]
const PLAY_BEFORE := ["veux", "viens", "va", "allons", "allez", "on", "peux", "faut", "envie",
	"aller", "venir", "veut"]
const AFFECTION := ["je t aime", "je t adore", "tu es mignon", "t es mignon", "trop mignon",
	"tu es mignonne", "tu es adorable", "t es adorable", "adorable", "tu es chou", "trop chou",
	"mon chou", "mon petit", "mon coeur", "mon ange", "mon tresor", "calin", "calins", "bisou",
	"bisous", "je tiens a toi", "tu m as manque", "tu m a manque", "tu me manques",
	"content de te voir", "contente de te voir", "heureux de te voir", "heureuse de te voir",
	"mon ami", "mon copain", "tu es mon ami", "caresse", "tu es beau", "t es beau",
	"tu es gentil", "t es gentil", "mon lumi", "petit lumi", "je suis la pour toi"]

const QWORDS := ["qui", "quoi", "que", "qu", "quel", "quelle", "quels", "quelles", "pourquoi",
	"comment", "ou", "quand", "combien", "lequel", "laquelle"]
const QSTART := ["est ce que", "est ce qu", "as tu", "es tu", "sais tu", "peux tu", "veux tu",
	"vas tu", "connais tu", "aimes tu", "vois tu", "crois tu", "penses tu", "dors tu", "y a t il"]
const OPENERS := ["lumi", "oh", "allez", "alors", "bon", "et", "hey", "dis", "eh", "ah", "tiens",
	"oui", "maintenant", "vite", "hop", "aller", "mais"]

const ARTICLES := ["un", "une", "le", "la", "l", "les", "des", "du"]
const CONNECTORS := ["de", "d", "du", "des"]
const PRE_ADJ := ["petit", "petite", "grand", "grande", "gros", "grosse", "joli", "jolie", "beau",
	"bel", "belle", "vieux", "vieil", "vieille", "jeune", "nouveau", "nouvel", "drole", "vrai",
	"vraie", "sacre", "super", "tres"]
const NOUN_STOP := ["tu", "je", "il", "elle", "on", "nous", "vous", "ils", "elles", "qui", "que",
	"qu", "et", "mais", "ou", "donc", "car", "avec", "pour", "comme", "tres", "trop", "vraiment",
	"aussi", "non", "oui", "lumi", "regarde", "hein", "la", "ici", "bas", "ca", "cela", "ceci",
	"ce", "cette", "ces", "mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses", "notre",
	"votre", "leur", "n", "ne", "pas", "plus", "est", "sont", "etait", "a", "ont", "c", "s", "t",
	"m", "j", "y", "en", "toi", "moi", "lui", "sur", "sous", "dans", "par", "si", "quand"]
const TEACH_BLACKLIST := ["idee", "blague", "question", "plaisir", "honte", "catastrophe",
	"nouvelle", "erreur", "chance", "histoire", "secret", "surprise", "mystere", "probleme", "peu",
	"bon", "bonne", "mauvais", "mauvaise", "raison", "facon", "maniere", "moment", "fois", "truc",
	"chose", "jeu", "journee", "jour", "soiree", "matinee", "semaine", "annee", "bonheur", "joie",
	"plaisanterie", "aventure", "reve", "cauchemar", "betise", "exemple", "ami", "amie"]
const NAME_STOP := ["comment", "pas", "la", "le", "les", "un", "une", "des", "du", "de", "tres",
	"bien", "content", "contente", "fatigue", "fatiguee", "triste", "heureux", "heureuse", "ici",
	"rentre", "rentree", "trop", "tout", "toi", "moi", "ton", "ta", "mon", "ma", "ami", "amie",
	"lumi", "et", "mais", "ou", "je", "tu", "il", "elle", "on", "nous", "vous", "que", "qui",
	"quoi", "donc", "car", "avec", "pour", "en", "y", "a", "au", "aux", "ce", "cette", "desole",
	"desolee", "pret", "prete", "vraiment", "aussi", "encore", "deja", "juste", "malade", "occupe",
	"occupee", "perdu", "perdue", "ok", "oui", "non", "ravi", "ravie", "enchante", "enchantee",
	"de", "retour", "proprietaire", "humain", "humaine", "pareil", "rien", "personne", "ca"]

const STOPWORDS := ["les", "des", "une", "est", "que", "qui", "quoi", "pas", "pour", "dans", "avec",
	"sur", "par", "mais", "donc", "car", "tu", "toi", "moi", "mon", "ton", "ses", "son", "sa",
	"ta", "ma", "mes", "tes", "nous", "vous", "ils", "elles", "elle", "lui", "leur", "ce", "cet",
	"cette", "ces", "ca", "cela", "ceci", "comme", "plus", "tres", "trop", "bien", "aussi",
	"encore", "deja", "alors", "oui", "non", "lumi", "est", "sont", "suis", "es", "etait", "ete",
	"avoir", "etre", "fait", "faire", "ai", "as", "avez", "ont", "va", "vas", "vais", "aux",
	"du", "de", "le", "la", "un", "et", "ou", "en", "au", "il", "je", "on", "ne", "se", "te",
	"me", "si", "quand", "comment", "pourquoi", "quel", "quelle", "hein", "tout", "tous", "toute"]

## Lexique de sentiment (formes normalisées, poids signés).
const SENTIMENT := {
	"merci": 0.8, "bravo": 1.0, "super": 0.7, "genial": 1.0, "bien": 0.5, "bon": 0.3,
	"bonne": 0.3, "content": 0.8, "contente": 0.8, "heureux": 1.0, "heureuse": 1.0, "joie": 0.8,
	"aime": 1.0, "adore": 1.2, "beau": 0.6, "belle": 0.6, "joli": 0.6, "jolie": 0.6,
	"mignon": 0.8, "mignonne": 0.8, "gentil": 0.8, "gentille": 0.8, "cool": 0.6, "chouette": 0.7,
	"top": 0.6, "parfait": 0.9, "magnifique": 1.0, "merveilleux": 1.0, "formidable": 1.0,
	"excellent": 1.0, "sympa": 0.6, "rigolo": 0.6, "drole": 0.5, "haha": 0.6, "hihi": 0.6,
	"hahaha": 0.6, "lol": 0.5, "mdr": 0.5, "bisou": 0.8, "bisous": 0.8, "calin": 0.8,
	"calins": 0.8, "adorable": 1.0, "fier": 0.6, "fiere": 0.6, "felicitations": 1.0,
	"amour": 0.8, "doue": 0.7, "intelligent": 0.6, "malin": 0.5, "sourire": 0.5, "youpi": 0.9,
	"chic": 0.5, "rire": 0.4, "manque": 0.3,
	"triste": -1.0, "mal": -0.6, "nul": -0.9, "nulle": -0.9, "mechant": -1.0, "mechante": -1.0,
	"vilain": -0.8, "vilaine": -0.8, "deteste": -1.2, "horrible": -1.0, "affreux": -1.0,
	"colere": -0.9, "fache": -0.8, "fachee": -0.8, "enerve": -0.8, "enervee": -0.8,
	"peur": -0.6, "ennuie": -0.5, "ennui": -0.5, "fatigue": -0.3, "fatiguee": -0.3,
	"malade": -0.7, "pleure": -0.8, "pleurer": -0.6, "mauvais": -0.7, "mauvaise": -0.7,
	"bete": -0.6, "idiot": -1.0, "idiote": -1.0, "stupide": -1.0, "arrete": -0.5,
	"dommage": -0.5, "zut": -0.4, "difficile": -0.3, "seul": -0.4, "seule": -0.4, "marre": -0.8,
	"deprime": -1.0, "decu": -0.8, "decue": -0.8, "inquiet": -0.5, "inquiete": -0.5,
	"honte": -0.7, "interdit": -0.5, "degoutant": -0.9, "beurk": -0.7, "aie": -0.4,
}
const NEGATORS := ["pas", "jamais", "ne", "n", "aucun", "aucune", "sans", "plus"]
const INTENSIFIERS := ["tres", "trop", "vraiment", "tellement", "si", "super", "hyper",
	"extremement", "vachement", "grave"]

static var _seq_cache := {}


## Analyse un message. Fonction pure et déterministe.
static func parse(text: String) -> Dictionary:
	var raw := text.strip_edges()
	var toks := tokenize(raw)
	var w := PackedStringArray()
	for t in toks:
		w.append(str(t["t"]))
	var is_q := _is_question(raw, w)
	var found := {}
	var slots := {}

	if _match_owner_name(raw, toks, w, slots):
		found["owner_name"] = true
	if _match_teach(raw, toks, w, slots):
		found["teach_name"] = true
	if _match_play(w):
		found["play"] = true
	var req := _match_actions(w)
	for k in req:
		if k == "target":
			slots["target"] = req[k]
		else:
			found[k] = true
	if not found.has("go_place") and not found.has("approach") and _match_come(w):
		found["come_here"] = true
	if _match_sleep(w):
		found["sleep"] = true
	if _match_look(w):
		found["look"] = true
	if _match_memory(w, is_q):
		found["memory_question"] = true
	if _match_how_are_you(w, is_q):
		found["how_are_you"] = true
	if _has_any(w, WHATS_UP):
		found["whats_up"] = true
	if _match_scold(w):
		found["scold"] = true
	# Compliments et affection : aussi sans les intensifs (« tu es très intelligent »).
	var plain := PackedStringArray()
	for t in w:
		if not t in ["tres", "vraiment", "tellement", "si", "hyper", "vachement", "grave"]:
			plain.append(t)
	if _match_praise(w) or _match_praise(plain):
		found["praise"] = true
	if _has_any(w, AFFECTION) or _has_any(plain, AFFECTION):
		found["affection"] = true
	if _match_farewell(raw, w):
		found["farewell"] = true
	if _match_greeting(w):
		found["greeting"] = true

	var intents: Array = []
	for it in PRIORITY:
		if found.has(it):
			intents.append(it)
	if is_q:
		intents.append("question")
		var qi := _first_qword(w)
		if qi != "":
			slots["qword"] = qi
	if intents.is_empty():
		intents.append("unknown")
	var intent: String = intents[0]

	var s := sentiment(raw, w)
	if intent == "praise":
		s = maxf(s, 0.35)
	elif intent == "affection":
		s = maxf(s, 0.45)
	elif intent == "scold":
		s = minf(s, -0.35)

	var conf := 0.2
	if intent in ["owner_name", "teach_name"]:
		conf = 0.9
	elif intent == "question":
		conf = 0.5
	elif intent != "unknown":
		conf = 0.8
	return {
		"intent": intent,
		"intents": intents,
		"slots": slots,
		"name": str(slots.get("name", "")),
		"sentiment": snappedf(s, 0.001),
		"is_question": is_q,
		"confidence": conf,
		"normalized": " ".join(Array(w).filter(func(x: String) -> bool: return not x.begins_with("|"))),
		"keywords": keywords(w),
	}


## Découpe en jetons {t: texte normalisé, s: début, e: fin (indices dans l'original)}.
## La ponctuation de fin de proposition devient un jeton « |x » (« |? », « |! », « |, »…).
static func tokenize(text: String) -> Array:
	var tokens: Array = []
	var cur := ""
	var cur_start := -1
	var n := text.length()
	for i in n:
		var ch := text[i]
		var low := ch.to_lower()
		var mapped := str(DialogueUtil.ACCENTS.get(low, low))
		if _is_word_char(ch, mapped):
			if cur_start < 0:
				cur_start = i
			cur += mapped
			continue
		if cur_start >= 0:
			tokens.append({"t": cur, "s": cur_start, "e": i})
			cur = ""
			cur_start = -1
		if BOUNDARY.contains(ch):
			if tokens.size() > 0 and str(tokens[-1]["t"]).begins_with("|"):
				# Ponctuation répétée (« ?! », « ... ») : on garde le signe le plus marquant.
				if ch == "?" or ch == "!":
					tokens[-1]["t"] = "|" + ch
				tokens[-1]["e"] = i + 1
			else:
				tokens.append({"t": "|" + ch, "s": i, "e": i + 1})
	if cur_start >= 0:
		tokens.append({"t": cur, "s": cur_start, "e": n})
	return tokens


static func _is_word_char(ch: String, mapped: String) -> bool:
	var c := mapped.unicode_at(0)
	if (c >= 97 and c <= 122) or (c >= 48 and c <= 57):
		return true
	return ch.to_lower() != ch.to_upper()   # lettres d'autres alphabets


# --- Recherche de séquences -------------------------------------------------------------------

static func _seq(phrase: String) -> PackedStringArray:
	if _seq_cache.has(phrase):
		return _seq_cache[phrase]
	var out := PackedStringArray()
	for t in tokenize(phrase):
		out.append(str(t["t"]))
	_seq_cache[phrase] = out
	return out


static func _find(w: PackedStringArray, phrase: String, from := 0) -> int:
	var s := _seq(phrase)
	var n := s.size()
	if n == 0:
		return -1
	for i in range(from, w.size() - n + 1):
		var ok := true
		for k in n:
			if w[i + k] != s[k]:
				ok = false
				break
		if ok:
			return i
	return -1


static func _has_any(w: PackedStringArray, phrases: Array) -> bool:
	for p in phrases:
		if _find(w, p) >= 0:
			return true
	return false


static func _clause_start(w: PackedStringArray, i: int) -> bool:
	return i == 0 or w[i - 1].begins_with("|") or w[i - 1] in OPENERS


## Premier indice d'un mot de `words` qui n'est pas précédé d'un mot de `not_after`.
static func _word_not_after(w: PackedStringArray, words: Array, not_after: Array) -> int:
	for i in w.size():
		if w[i] in words and (i == 0 or not (w[i - 1] in not_after)):
			return i
	return -1


## Signe de ponctuation qui termine la proposition contenant l'indice i ("" en fin de texte).
static func _clause_end(w: PackedStringArray, i: int) -> String:
	for k in range(i, w.size()):
		if w[k].begins_with("|") and w[k] != "|,":
			return w[k]
	return ""


# --- Intentions -------------------------------------------------------------------------------

static func _is_question(raw: String, w: PackedStringArray) -> bool:
	if raw.contains("?"):
		return true
	if raw.contains("!") or w.is_empty():
		return false
	if w[0] in QWORDS:
		return true
	for p in QSTART:
		if _find(w, p) == 0:
			return true
	return false


static func _first_qword(w: PackedStringArray) -> String:
	for t in w:
		if t in ["pourquoi", "comment", "ou", "quand", "combien", "qui", "quoi", "quel", "quelle",
				"quels", "quelles"]:
			return t
	return ""


static func _match_greeting(w: PackedStringArray) -> bool:
	if _has_any(w, GREETING):
		return true
	return w.size() > 0 and w[0] in GREETING_START


static func _match_farewell(raw: String, w: PackedStringArray) -> bool:
	if _has_any(w, FAREWELL):
		return true
	var i := _find(w, "a plus")
	if i >= 0 and _clause_start(w, i):
		return true
	var low := raw.to_lower()
	return low.contains("à+") or low.begins_with("a+")


static func _match_how_are_you(w: PackedStringArray, is_q: bool) -> bool:
	if _has_any(w, HOW_ARE_YOU):
		return true
	if _find(w, "ca va") >= 0 and (is_q or _find(w, "et toi") >= 0):
		return true
	return is_q and _find(w, "et toi") >= 0


static func _match_come(w: PackedStringArray) -> bool:
	if _has_any(w, COME):
		return true
	if _find(w, "d ou") >= 0:
		return false
	if _word_not_after(w, ["viens", "venez", "reviens"], ["je", "j", "ou"]) >= 0:
		return true
	var i := _find(w, "approche")
	return i >= 0 and (_clause_start(w, i) or (i + 1 < w.size() and w[i + 1] in ["toi", "ici", "lumi"]))


const GO_VERBS := ["va", "vas", "aller", "allez", "cours", "courez", "file", "filez", "marche", "rends", "emmene"]
const GO_SKIP := ["voir", "regarder", "a", "au", "aux", "vers", "jusqu", "jusque", "dans", "sur", "chez",
	"de", "du", "des", "le", "la", "l", "les", "un", "une", "ce", "cette", "donc", "te", "toi", "lumi",
	"maintenant", "vite", "pres", "cote", "pour", "y", "d", "bien", "un", "peu"]
const GO_NOT_PLACE := ["ailleurs", "loin", "plus", "dormir", "coucher", "lit", "jouer", "manger", "sieste", "reposer", "bien", "mal",
	"droite", "gauche", "devant", "derriere", "ici", "la", "toi", "moi", "chercher", "voir", "faire"]
const TARGET_END := ["et", "puis", "ensuite", "pour", "mais", "parce", "car", "si", "donc", "stp", "svp", "s"]


## Mot(s) cibles après l'indice i (articles et prépositions sautés), sans ponctuation. Peut être vide.
static func _target_after(w: PackedStringArray, i: int, skip: Array) -> String:
	var out: Array = []
	var k := i + 1
	while k < w.size() and w[k] in skip and not w[k].begins_with("|"):
		k += 1
	while k < w.size() and out.size() < 3 and not w[k].begins_with("|") and not w[k] in TARGET_END:
		if not w[k] in skip or out.size() > 0:
			out.append(w[k])
		k += 1
	return " ".join(PackedStringArray(out))


## Demandes d'action avec cible : aller (lieu), s'approcher d'un objet, sauter, manger.
## Renvoie {intent: true, target: String} (vide si rien).
static func _match_actions(w: PackedStringArray) -> Dictionary:
	var out := {}
	var neg := _find(w, "ne fais pas") >= 0 or _has_any(w, ["mange pas", "ne mange pas", "ne saute pas", "saute pas", "ne va pas", "va pas"])
	if neg:
		return out
	# S'approcher d'un objet : « approche-toi de la lanterne », « va près de l'arbre ».
	var ia := _find(w, "approche")
	if ia >= 0 and ia + 1 < w.size():
		var j := ia + 1
		if w[j] in ["toi", "t"]:
			j += 1
		if j < w.size() and w[j] in ["de", "du", "des", "d"]:
			var tg := _target_after(w, j, GO_SKIP)
			if tg != "":
				out["approach"] = true
				out["target"] = tg
				return out
	var ip := _find(w, "pres de")
	if ip < 0:
		ip = _find(w, "cote de")
	if ip >= 0 and _word_not_after(w, GO_VERBS, ["je", "tu", "il", "on", "ne", "n"]) >= 0:
		var tg2 := _target_after(w, ip + 1, GO_SKIP)
		if tg2 != "" and not tg2 in GO_NOT_PLACE and not tg2 in ["moi", "toi"]:
			out["approach"] = true
			out["target"] = tg2
			return out
	var ig := _word_not_after(w, GO_VERBS, PRONOUNS_BEFORE_VERB + ["pas"])
	if ig >= 0 and ig + 1 < w.size() and w[ig + 1] in ["tu", "t", "vous", "on", "il", "elle", "je"]:
		ig = -1   # « comment vas-tu ? » : inversion, pas un ordre
	if ig >= 0 and not _has_any(w, ["va dormir", "va te coucher", "va au lit", "va jouer", "va manger", "va te reposer", "va bien"]):
		var tg3 := _target_after(w, ig, GO_SKIP)
		if tg3 != "" and not tg3 in GO_NOT_PLACE:
			out["go_place"] = true
			out["target"] = tg3
			return out
	var ij := _word_not_after(w, ["saute", "sautes", "sautez", "grimpe", "grimpes", "monte", "montez"], PRONOUNS_BEFORE_VERB + ["pas"])
	if ij >= 0:
		out["jump"] = true
		out["target"] = _target_after(w, ij, ["sur", "dessus", "le", "la", "l", "un", "une", "au", "aux"])
		return out
	var ie := _word_not_after(w, ["mange", "manges", "mangez", "goute", "croque"], PRONOUNS_BEFORE_VERB + ["pas", "ai", "as", "a", "avons", "avez", "ont", "vais", "vas", "va"])
	if ie >= 0:
		out["eat"] = true
		out["target"] = _target_after(w, ie, ["le", "la", "l", "les", "un", "une", "des", "du", "ca", "ce", "cette"])
		return out
	return out


static func _match_look(w: PackedStringArray) -> bool:
	if _has_any(w, LOOK):
		return true
	return _word_not_after(w, LOOK_WORDS, PRONOUNS_BEFORE_VERB) >= 0


static func _match_praise(w: PackedStringArray) -> bool:
	for p in PRAISE:
		var i := _find(w, p)
		if i >= 0:
			return true
	var t := _find(w, "tres bien")
	if t >= 0 and _clause_start(w, t):
		return true
	var s := _find(w, "super")
	if s >= 0 and (_clause_start(w, s) and (s + 1 >= w.size() or w[s + 1].begins_with("|"))):
		return true
	return false


static func _match_scold(w: PackedStringArray) -> bool:
	if _has_any(w, SCOLD):
		return true
	if _word_not_after(w, ["arrete", "arretez"], ["je", "j", "m", "il", "elle", "on", "s", "t", "ca"]) >= 0:
		return true
	var p := _find(w, "pas bien")
	if p >= 0 and _clause_start(w, p):
		return true
	var n := _find(w, "non")
	while n >= 0:
		if n + 1 < w.size() and w[n + 1] == "|!":
			return true
		n = _find(w, "non", n + 1)
	return false


static func _match_memory(w: PackedStringArray, is_q: bool) -> bool:
	if _has_any(w, MEMORY):
		return true
	if _has_any(w, MEMORY_TIME):
		return is_q or "tu" in w or "t" in w or "toi" in w
	return false


static func _match_sleep(w: PackedStringArray) -> bool:
	if _has_any(w, SLEEP):
		return true
	var i := _find(w, "dors")
	if i >= 0 and _clause_start(w, i):
		return true
	var d := _find(w, "dormir")
	return d > 0 and w[d - 1] in ["va", "aller", "faut", "devrais", "dois", "allez"]


static func _match_play(w: PackedStringArray) -> bool:
	if _has_any(w, PLAY):
		return true
	var i := _find(w, "jouer")
	while i >= 0:
		for k in range(maxi(0, i - 2), i):
			if w[k] in PLAY_BEFORE:
				return true
		if _clause_start(w, i):
			return true
		i = _find(w, "jouer", i + 1)
	return false


static func _match_teach(raw: String, toks: Array, w: PackedStringArray, slots: Dictionary) -> bool:
	if _find(w, "est ce que") == 0 or _find(w, "est ce qu") == 0:
		return false
	# « c'est une pomme », « ceci est un caillou », « voici une fleur »…
	for trig in ["c est", "ceci est", "cela est", "voici", "voila"]:
		var i := _find(w, trig)
		while i >= 0:
			var j := i + _seq(trig).size()
			if j < w.size() and w[j] in ARTICLES:
				var np := _noun_phrase(raw, toks, w, j + 1, false)
				if not np.is_empty() and _clause_end(w, int(np["last"])) != "|?":
					slots["name"] = np["text"]
					slots["article"] = w[j]
					return true
			i = _find(w, trig, i + 1)
	# « ça s'appelle une marguerite », « cette fleur s'appelle Rosie », « on appelle ça un gué »
	for trig in ["s appelle", "se nomme", "se nomment", "s appellent", "on appelle ca"]:
		var i := _find(w, trig)
		if i < 0:
			continue
		var clause_from := i
		while clause_from > 0 and not w[clause_from - 1].begins_with("|"):
			clause_from -= 1
		if "comment" in w.slice(clause_from, mini(w.size(), i + 4)):
			continue
		var j := i + _seq(trig).size()
		var art := ""
		if j < w.size() and w[j] in ARTICLES:
			art = w[j]
			j += 1
		var np := _noun_phrase(raw, toks, w, j, art == "")
		if np.is_empty() or _clause_end(w, int(np["last"])) == "|?":
			continue
		slots["name"] = np["text"]
		slots["article"] = art
		return true
	return false


## Groupe nominal à partir de l'indice j : {text, first, last} ou {} si invalide.
static func _noun_phrase(raw: String, toks: Array, w: PackedStringArray, j: int, keep_case: bool) -> Dictionary:
	var idx: Array[int] = []
	var k := j
	while k < w.size() and idx.size() < 4:
		var t := w[k]
		if t.begins_with("|") or t in NOUN_STOP:
			break
		if t in CONNECTORS:
			if idx.is_empty() or k + 1 >= w.size() or w[k + 1].begins_with("|") or w[k + 1] in NOUN_STOP:
				break
		idx.append(k)
		k += 1
	while idx.size() > 1 and w[idx[0]] in PRE_ADJ:
		idx.pop_front()
	while idx.size() > 0 and w[idx[-1]] in CONNECTORS:
		idx.pop_back()
	if idx.is_empty() or w[idx[0]] in TEACH_BLACKLIST or w[idx[0]] in CONNECTORS:
		return {}
	var c0 := w[idx[0]].unicode_at(0)
	if c0 >= 48 and c0 <= 57:
		return {}
	var s := int(toks[idx[0]]["s"])
	var e := int(toks[idx[-1]]["e"])
	var text := raw.substr(s, e - s).strip_edges()
	if not keep_case:
		text = text.to_lower()
	return {"text": text, "first": idx[0], "last": idx[-1]}


static func _match_owner_name(raw: String, toks: Array, w: PackedStringArray, slots: Dictionary) -> bool:
	var any := ["je m appelle", "mon nom est", "mon nom c est", "mon prenom est",
		"mon prenom c est", "appelle moi", "tu peux m appeler", "on m appelle", "je me nomme",
		"mon petit nom c est"]
	var cap_only := ["moi c est", "je suis"]
	for list in [any, cap_only]:
		for trig in list:
			var i := _find(w, trig)
			if i < 0:
				continue
			var name := _name_phrase(raw, toks, w, i + _seq(trig).size(), list == cap_only)
			if name != "":
				slots["name"] = name
				return true
	return false


## Prénom (1 à 3 mots) à partir de l'indice j ; "" si ce n'est pas un prénom plausible.
static func _name_phrase(raw: String, toks: Array, w: PackedStringArray, j: int, need_cap: bool) -> String:
	var idx: Array[int] = []
	var k := j
	while k < w.size() and idx.size() < 3:
		var t := w[k]
		if t.begins_with("|") or t in NAME_STOP:
			break
		for ch in t:
			if not (ch.unicode_at(0) >= 97 and ch.unicode_at(0) <= 122):
				return ""
		idx.append(k)
		k += 1
	if idx.is_empty() or w[idx[0]].length() < 2:
		return ""
	var s := int(toks[idx[0]]["s"])
	var e := int(toks[idx[-1]]["e"])
	var text := raw.substr(s, e - s).strip_edges()
	var first := text.left(1)
	if need_cap and first == first.to_lower():
		return ""
	if text == text.to_lower() or (text == text.to_upper() and text.length() > 1):
		text = _title_case(text.to_lower())
	return text


static func _title_case(text: String) -> String:
	var out := ""
	var up := true
	for ch in text:
		out += ch.to_upper() if up else ch
		up = ch == " " or ch == "-" or ch == "'" or ch == "’"
	return out


# --- Sentiment et mots-clés --------------------------------------------------------------------

## Polarité −1..1 : lexique, négation (pas, jamais…), intensifs (très, trop…), « ! », émoticônes.
static func sentiment(raw: String, w: PackedStringArray) -> float:
	var total := 0.0
	for i in w.size():
		var t := w[i]
		if t == "mal" and i > 0 and w[i - 1] == "pas":
			total += 0.5   # « pas mal » : plutôt positif
			continue
		var v := float(SENTIMENT.get(t, 0.0))
		if v == 0.0:
			continue
		var neg := false
		var boost := 1.0
		for k in range(maxi(0, i - 3), i):
			if w[k].begins_with("|"):
				neg = false
				boost = 1.0
				continue
			if w[k] in NEGATORS:
				neg = true
			if w[k] in INTENSIFIERS:
				boost = 1.5
		if neg:
			v *= -0.8
		total += v * boost
	if _find(w, "trop bien") >= 0:
		total += 0.6
	if _find(w, "ras le bol") >= 0:
		total -= 0.9
	for emo in [":)", ":-)", ":D", "<3", "♥", "❤", "😊", "😀", "😍", "🥰", "😄"]:
		if raw.contains(emo):
			total += 0.8
	for emo in [":(", ":-(", "😢", "😭", "😞", "😠", ":'("]:
		if raw.contains(emo):
			total -= 0.8
	if total != 0.0:
		total *= 1.0 + 0.15 * mini(raw.count("!"), 2)
	return clampf(tanh(total * 0.8), -1.0, 1.0)


static func keywords(w: PackedStringArray) -> Array[String]:
	var out: Array[String] = []
	for t in w:
		if t.begins_with("|") or t.length() < 3 or t in STOPWORDS or t in out:
			continue
		out.append(t)
		if out.size() >= 8:
			break
	return out
