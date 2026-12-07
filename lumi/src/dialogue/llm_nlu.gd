class_name LlmNlu
extends RefCounted
## Compréhension des messages par le modèle de langage local : second étage après Nlu.
##
## 1. Règles d'abord : rules_suffice(Nlu.parse(text)) -> on garde le résultat des règles, sans
##    appeler le modèle (prénom, nom enseigné, demandes connues, salutation courte…).
## 2. Sinon : messages() + response_format() donnent une requête courte qui oblige une sortie JSON
##    (llama-server : response_format json_schema) ; interpret() la lit avec un analyseur tolérant
##    (blocs ```json, texte autour) et renvoie un résultat au MÊME format que Nlu.parse.
##
## Garde-fous (les sorties du modèle ne sont jamais exécutées, seulement lues comme données) :
## - tout nom, objet, lieu ou mot extrait doit figurer dans le texte du propriétaire (comparaison
##   en minuscules, sans accents, au pluriel près) ; sinon le champ est retiré (« dropped ») ;
## - étiquette inconnue, confiance basse ou champ obligatoire absent -> « chitchat » (bavardage) ;
## - champs bornés en longueur, valeurs hors des listes ignorées.

const TIMEOUT_S := 8.0           ## délai de la requête de compréhension (temps réel)
const MAX_TOKENS := 96
const MIN_CONFIDENCE := 0.45
const MAX_SLOT_CHARS := 40
const MAX_SLOT_WORDS := 5
const WEAK_MAX_WORDS := 5        ## salutation, compliment… : les règles suffisent pour un message court

## Intentions reconnues par les règles qui se suffisent à elles-mêmes.
const RULE_STRONG := ["owner_name", "teach_name", "come_here", "look", "sleep", "play",
	"memory_question", "how_are_you", "whats_up", "farewell"]
## Intentions des règles fiables seulement pour un message court (sinon le modèle peut en voir plus).
const RULE_WEAK := ["greeting", "praise", "scold", "affection"]

## Étiquettes proposées au modèle -> intention interne (format Nlu).
const LABELS := {
	"salutation": "greeting", "au_revoir": "farewell", "comment_ca_va": "how_are_you",
	"prenom_proprietaire": "owner_name", "enseigner": "teach_name",
	"question_sur_lumi": "ask_about_lumi", "demande_action": "request", "compliment": "praise",
	"affection": "affection", "reproche": "scold", "preference": "preference",
	"humeur_proprietaire": "owner_mood", "autre_question": "question", "bavardage": "chitchat",
}
## Action demandée -> requête de l'esprit.
const ACTIONS := {"viens": "come_here", "regarde": "look", "dors": "sleep", "mange": "eat",
	"joue": "play", "saute": "jump", "va": "go_place", "approche": "approach"}
const ABOUT := ["activite", "ressenti", "gouts", "souvenir", "objet", "lieu", "mot"]
## Intentions ajoutées par ce module (en plus de Nlu.INTENTS).
const EXTRA_INTENTS := ["ask_about_lumi", "preference", "owner_mood", "chitchat", "teach_place",
	"teach_word", "eat", "jump", "go_place", "approach", "request"]
## Requêtes que l'esprit sait recevoir (voir Social.REQUEST_TTL).
const REQUESTS := ["come_here", "look", "sleep", "play", "eat", "jump", "go_place", "approach"]

const PROMPT := """Tu analyses un message écrit par le propriétaire de Lumi, un petit être artificiel qui vit dans un monde virtuel. Tu ne réponds pas au message : tu renvoies seulement un objet JSON.

Choisis categorie parmi :
- demande_action : il demande à Lumi de FAIRE quelque chose maintenant, même poliment ou en question (« tu veux bien… ? », « tu peux… ? »). detail : viens (venir près de lui), regarde, dors, mange, joue, saute, va (aller à un endroit), approche (s'approcher d'une chose). extrait : la chose ou l'endroit visé.
- question_sur_lumi : une question sur Lumi lui-même : ce qu'il fait, ce qu'il ressent (faim, peur, sommeil…), ce qu'il aime ou préfère, ce qu'il se rappelle. detail : activite, ressenti, gouts ou souvenir. extrait : la chose dont on parle.
- comment_ca_va : il demande si Lumi va bien.
- enseigner : il apprend à Lumi le nom d'une chose qu'il montre (detail : objet) ou de l'endroit où ils sont (detail : lieu), ou il explique ce que veut dire un mot par une définition (detail : mot). extrait : le nom ou le mot appris.
- prenom_proprietaire : il dit son propre prénom. extrait : le prénom.
- preference : il dit ce que LUI aime (detail : aime) ou n'aime pas (detail : aime_pas). extrait : la chose.
- humeur_proprietaire : il dit comment LUI se sent (« je suis fatigué », « je suis content ») ou comment s'est passée sa journée. extrait : le mot de l'humeur.
- compliment : il félicite Lumi pour ce qu'il a fait, ou lui dit qu'il est fort, doué, intelligent.
- affection : il dit à Lumi qu'il l'aime, qu'il est mignon, ou lui fait un câlin.
- reproche : il gronde Lumi ou lui dit d'arrêter.
- salutation : il dit bonjour. au_revoir : il s'en va, dit à plus tard ou bonne nuit.
- autre_question : une question qui ne porte pas sur Lumi : le monde, la nature, l'heure, le temps, « pourquoi… ? ».
- bavardage : il raconte sa journée, le temps qu'il fait, ce que LUI a fait, ou autre chose.

detail et extrait restent vides s'ils ne servent pas. extrait est copié mot pour mot du message, sans article. sentiment : de -1 (négatif) à 1 (positif). taux_certitude : de 0 à 1.

Exemples :
Message : tu peux venir près de moi ?
{"categorie":"demande_action","detail":"viens","extrait":"","sentiment":0.2,"taux_certitude":0.9}
Message : file au nid maintenant
{"categorie":"demande_action","detail":"va","extrait":"nid","sentiment":0,"taux_certitude":0.9}
Message : approche toi de la grosse pierre
{"categorie":"demande_action","detail":"approche","extrait":"grosse pierre","sentiment":0,"taux_certitude":0.9}
Message : t'aimes bien la neige ?
{"categorie":"question_sur_lumi","detail":"gouts","extrait":"neige","sentiment":0.1,"taux_certitude":0.9}
Message : t'as sommeil ?
{"categorie":"question_sur_lumi","detail":"ressenti","extrait":"","sentiment":0,"taux_certitude":0.9}
Message : regarde, ça s'appelle une libellule
{"categorie":"enseigner","detail":"objet","extrait":"libellule","sentiment":0.3,"taux_certitude":0.9}
Message : une colline, c'est une petite montagne
{"categorie":"enseigner","detail":"mot","extrait":"colline","sentiment":0,"taux_certitude":0.85}
Message : moi je déteste le bruit
{"categorie":"preference","detail":"aime_pas","extrait":"bruit","sentiment":-0.4,"taux_certitude":0.9}
Message : je suis tout triste aujourd'hui
{"categorie":"humeur_proprietaire","detail":"","extrait":"triste","sentiment":-0.6,"taux_certitude":0.9}
Message : je suis crevé ce soir
{"categorie":"humeur_proprietaire","detail":"","extrait":"crevé","sentiment":-0.4,"taux_certitude":0.9}
Message : c'est quoi une étoile filante ?
{"categorie":"autre_question","detail":"","extrait":"","sentiment":0,"taux_certitude":0.85}
Message : t'es trop doué
{"categorie":"compliment","detail":"","extrait":"","sentiment":0.8,"taux_certitude":0.9}
Message : j'ai bu un café ce matin
{"categorie":"bavardage","detail":"","extrait":"","sentiment":0,"taux_certitude":0.8}
Message : allez j'y vais, à plus
{"categorie":"au_revoir","detail":"","extrait":"","sentiment":0,"taux_certitude":0.9}"""

## Précisions permises pour chaque étiquette (vide : pas de champ detail).
const DETAILS := {
	"demande_action": ["viens", "regarde", "dors", "mange", "joue", "saute", "va", "approche"],
	"question_sur_lumi": ["activite", "ressenti", "gouts", "souvenir"],
	"enseigner": ["objet", "lieu", "mot"],
	"preference": ["aime", "aime_pas"],
}
## Étiquettes qui portent un extrait du message.
const WITH_EXTRACT := ["demande_action", "question_sur_lumi", "enseigner", "prenom_proprietaire",
	"preference", "humeur_proprietaire"]
const LABEL_ORDER := ["demande_action", "question_sur_lumi", "comment_ca_va", "enseigner",
	"prenom_proprietaire", "preference", "humeur_proprietaire", "compliment", "affection",
	"reproche", "salutation", "au_revoir", "autre_question", "bavardage"]
## Mots d'humeur reconnus si le modèle n'en donne pas (formes normalisées).
const MOODS := ["fatigue", "fatiguee", "creve", "crevee", "epuise", "epuisee", "content",
	"contente", "heureux", "heureuse", "triste", "malade", "stresse", "stressee", "enerve",
	"enervee", "fache", "fachee", "deprime", "deprimee", "nul", "nulle", "bien", "mal", "seul",
	"seule", "inquiet", "inquiete", "claque", "claquee", "joyeux", "joyeuse", "ravi", "ravie"]


## Schéma JSON de la réponse : objet plat, tous les champs obligatoires (llama-server en fait une
## grammaire qui range les champs par ordre alphabétique : categorie, detail, extrait, sentiment,
## taux_certitude). detail est une liste fermée ; interpret() vérifie qu'il convient à la catégorie.
static func schema() -> Dictionary:
	var details: Array = [""]
	for k in DETAILS:
		for d in DETAILS[k]:
			if not d in details:
				details.append(d)
	return {"type": "object", "properties": {
		"categorie": {"type": "string", "enum": LABEL_ORDER},
		"detail": {"type": "string", "enum": details},
		"extrait": {"type": "string", "maxLength": MAX_SLOT_CHARS},
		"sentiment": {"type": "number"},
		"taux_certitude": {"type": "number"},
	}, "required": ["categorie", "detail", "extrait", "sentiment", "taux_certitude"], "additionalProperties": false}


## Vrai si le résultat des règles suffit (aucun appel au modèle).
static func rules_suffice(r: Dictionary) -> bool:
	var it := str(r.get("intent", "unknown"))
	var w := str(r.get("normalized", "")).split(" ", false)
	if it in ["owner_name", "teach_name"]:
		return str(r.get("name", "")) != ""
	if it in ["come_here", "look"] and _has_object(w):
		return false   # « approche-toi de l'arbre », « va voir le caillou » : le modèle extrait la cible
	if it in ["go_place", "approach"]:
		return str((r.get("slots", {}) as Dictionary).get("target", "")) != ""
	if it in ["jump", "eat"]:
		return true
	if it in RULE_STRONG:
		return true
	if it in RULE_WEAK:
		return w.size() <= WEAK_MAX_WORDS
	return false


## Un groupe nominal (article + nom) suit-il la demande ? (« la bas », « un peu » ne comptent pas)
static func _has_object(w: PackedStringArray) -> bool:
	for i in range(0, w.size() - 1):
		if w[i] in Nlu.ARTICLES + ["au", "aux"] and not w[i + 1] in Nlu.NOUN_STOP \
				and not w[i + 1] in ["bas", "peu", "coup", "oeil"] and not w[i + 1].begins_with("|"):
			return true
	return false


## Conversation de la requête de compréhension. last_lumi : dernière phrase de Lumi (contexte).
static func messages(text: String, last_lumi := "") -> Array:
	var user := ""
	if last_lumi != "":
		user += "(Lumi venait de dire : « %s »)\n" % DialogueUtil.clean_line(last_lumi, 160)
	user += "Message : " + DialogueUtil.clean_line(text, 400)
	return [{"role": "system", "content": PROMPT}, {"role": "user", "content": user}]


## Champ response_format (llama-server : sortie contrainte par le schéma JSON).
static func response_format() -> Dictionary:
	return {"type": "json_schema", "json_schema": {"name": "comprehension", "schema": schema()}}


## Analyseur tolérant : objet JSON, éventuellement entouré de texte ou d'un bloc ```json.
## null si rien de lisible.
static func parse_tolerant(raw: String) -> Variant:
	var s := raw.strip_edges()
	var a := s.find("{")
	var b := s.rfind("}")
	if a < 0 or b <= a:
		return null
	var j: Variant = LlmClient.parse_json(s.substr(a, b - a + 1).to_utf8_buffer())
	return j if j is Dictionary else null


## Réponse brute du modèle -> {ok, nlu, dropped: Array[String], error}.
## nlu suit le format de Nlu.parse (+ source = "llm", label = étiquette du modèle).
## ok = false si la réponse est illisible : l'appelant garde alors le résultat des règles.
## Format attendu : {categorie, detail, extrait, sentiment, taux_certitude} (noms choisis pour que
## l'ordre alphabétique, imposé par la grammaire de llama-server, soit l'ordre logique) ; par
## tolérance, intent, confidence, action, about, liked, name, target et word sont aussi lus.
static func interpret(raw: String, text: String, rules: Dictionary = {}) -> Dictionary:
	if rules.is_empty():
		rules = Nlu.parse(text)
	var j: Variant = parse_tolerant(raw)
	if j == null:
		return {"ok": false, "nlu": rules, "dropped": [], "error": "réponse non JSON"}
	var dropped: Array[String] = []
	var label := _word(j.get("categorie", j.get("intent"))).replace(" ", "_")
	if label == "question":
		label = "autre_question"
	if not LABELS.has(label):
		dropped.append("intent")
		label = "bavardage"
	var conf := clampf(_num(j.get("taux_certitude", j.get("confidence")), 0.6), 0.0, 1.0)
	if conf < MIN_CONFIDENCE:
		label = "bavardage"
	var sent := clampf(_num(j.get("sentiment"), float(rules.get("sentiment", 0.0))), -1.0, 1.0)
	var detail := _word(j.get("detail"))
	for alt in ["action", "about", "liked"]:
		if detail == "":
			detail = _word(j.get(alt))
	if detail == "oui":
		detail = "aime"
	elif detail == "non":
		detail = "aime_pas"
	if not detail in DETAILS.get(label, []):
		detail = ""
	# Extrait : doit figurer dans le message (sinon retiré).
	var extract := ""
	for key in ["extrait", "target", "name", "word"]:
		var v: Variant = j.get(key)
		if not v is String or str(v).strip_edges() == "":
			continue
		var span := find_span(str(v), text)
		if span == "":
			dropped.append("extrait" if key == "extrait" else key)
		elif extract == "":
			extract = span
	if not label in WITH_EXTRACT:
		extract = ""

	label = _coherent(label, text, rules)
	if not label in WITH_EXTRACT:
		extract = ""
	if not detail in DETAILS.get(label, []):
		detail = ""
	var slots := {}
	var intent := str(LABELS[label])
	if label == "bavardage" and str(rules.get("intent", "")) in RULE_WEAK + ["farewell"]:
		intent = str(rules["intent"])   # le modèle ne voit rien de plus : on garde les règles
	match label:
		"demande_action":
			intent = str(ACTIONS.get(detail, "request"))
			if detail != "":
				slots["action"] = detail
			if extract != "" and intent in ["go_place", "approach", "jump", "eat", "look", "request"]:
				slots["target"] = extract
			if intent == "approach" and extract == "":
				intent = "come_here"   # « approche-toi » : vers le propriétaire
		"question_sur_lumi":
			slots["about"] = detail
			intent = {"souvenir": "memory_question", "activite": "whats_up", "ressenti": "how_are_you"}.get(detail, "ask_about_lumi")
			if extract != "":
				slots["target"] = extract
		"enseigner":
			slots["about"] = detail
			if extract == "":
				intent = "chitchat"
			elif detail == "mot":
				intent = "teach_word"
				slots["word"] = extract
			elif detail == "lieu":
				intent = "teach_place"
				slots["name"] = extract
			else:
				slots["name"] = extract
				slots["article"] = _article_before(text, extract)
		"prenom_proprietaire":
			var n := _owner_name(extract)
			if n == "":
				if extract != "":
					dropped.append("extrait")
				intent = "chitchat"
			else:
				slots["name"] = n
		"preference":
			if extract == "":
				intent = "chitchat"
			else:
				slots["target"] = extract
				slots["liked"] = "non" if detail == "aime_pas" or (detail == "" and _negative(text)) else "oui"
		"humeur_proprietaire":
			var mood := extract if extract != "" else _mood_word(text)
			if mood != "":
				slots["word"] = mood

	var is_q := bool(rules.get("is_question", false)) or label in ["autre_question", "question_sur_lumi", "comment_ca_va"]
	var intents: Array = [intent]
	for r in rules.get("intents", []):
		if str(r) != "unknown" and not str(r) in intents and not str(r) in REQUESTS:
			intents.append(str(r))
	var rs: Dictionary = rules.get("slots", {})
	if is_q and rs.has("qword"):
		slots["qword"] = rs["qword"]
	return {"ok": true, "dropped": dropped, "error": "", "nlu": {
		"intent": intent, "intents": intents, "slots": slots, "name": str(slots.get("name", "")),
		"sentiment": snappedf(sent, 0.001), "is_question": is_q, "confidence": snappedf(conf, 0.01),
		"normalized": str(rules.get("normalized", "")), "keywords": rules.get("keywords", []),
		"source": "llm", "label": label}}


## Corrections de cohérence (le modèle de 1 à 3 milliards de paramètres se trompe sur ces cas) :
## une question « sur Lumi » s'adresse à lui ; « je suis + humeur » parle du propriétaire.
static func _coherent(label: String, text: String, rules: Dictionary) -> String:
	var w := PackedStringArray(Nlu.tokenize(text).map(func(t: Dictionary) -> String: return str(t["t"])))
	var to_lumi := false
	for x in ["tu", "t", "te", "toi", "ton", "ta", "tes", "lumi", "vous"]:
		if x in w:
			to_lumi = true
	if label == "preference" and to_lumi and bool(rules.get("is_question", false)):
		return "question_sur_lumi"   # « c'est quoi ton coin préféré ? » : les goûts de Lumi
	if label in ["question_sur_lumi", "comment_ca_va"] and not to_lumi:
		return "autre_question" if bool(rules.get("is_question", false)) else "bavardage"
	if label in ["compliment", "bavardage", "preference", "affection"]:
		for i in w.size():
			if (w[i] == "suis" and i > 0 and w[i - 1] in ["je", "j"]) or w[i] in ["chui", "jsuis"] or (w[i] == "sens" and i > 1 and w[i - 1] == "me"):
				for k in range(i + 1, mini(i + 4, w.size())):
					if w[k] in MOODS:
						return "humeur_proprietaire"
	return label


static func _word(v: Variant) -> String:
	return DialogueUtil.fold(str(v)).strip_edges() if v is String else ""


static func _negative(text: String) -> bool:
	var w := " " + " ".join(Nlu.tokenize(text).map(func(t: Dictionary) -> String: return str(t["t"]))) + " "
	for n in [" pas ", " jamais ", " deteste ", " horreur ", " supporte pas "]:
		if w.contains(n):
			return true
	return false


static func _mood_word(text: String) -> String:
	for t in Nlu.tokenize(text):
		if str(t["t"]) in MOODS:
			return text.substr(int(t["s"]), int(t["e"]) - int(t["s"]))
	return ""


## Morceau du texte original qui correspond à `value` (comparaison normalisée, au pluriel près),
## ou "" si `value` n'y figure pas. Renvoie la forme écrite par le propriétaire.
static func find_span(value: String, text: String) -> String:
	var v := value.strip_edges()
	if v == "" or v.length() > MAX_SLOT_CHARS:
		return ""
	var vt := Nlu.tokenize(v).filter(func(t: Dictionary) -> bool: return not str(t["t"]).begins_with("|"))
	if vt.is_empty() or vt.size() > MAX_SLOT_WORDS:
		return ""
	# Les articles en tête du champ ne comptent pas (« le nid » -> « nid »).
	while vt.size() > 1 and str(vt[0]["t"]) in Nlu.ARTICLES:
		vt.remove_at(0)
	var tt := Nlu.tokenize(text).filter(func(t: Dictionary) -> bool: return not str(t["t"]).begins_with("|"))
	for i in range(0, tt.size() - vt.size() + 1):
		var ok := true
		for k in vt.size():
			if not _same_word(str(tt[i + k]["t"]), str(vt[k]["t"])):
				ok = false
				break
		if ok:
			return text.substr(int(tt[i]["s"]), int(tt[i + vt.size() - 1]["e"]) - int(tt[i]["s"]))
	return ""


## Une ligne pour le prompt de réponse : ce que Lumi a compris du message.
static func describe(nlu: Dictionary) -> String:
	var it := str(nlu.get("intent", ""))
	var sl: Dictionary = nlu.get("slots", {})
	var tg := str(sl.get("target", ""))
	match it:
		"come_here": return "il te demande de venir près de lui"
		"look": return "il te demande de regarder"
		"sleep": return "il te demande d'aller dormir"
		"play": return "il te propose de jouer"
		"eat": return "il te demande de manger"
		"jump": return "il te demande de sauter"
		"go_place": return "il te demande d'aller " + (("à « %s »" % tg) if tg != "" else "quelque part")
		"approach": return "il te demande de t'approcher de « %s »" % tg
		"request": return "il te demande de faire quelque chose que tu ne comprends pas bien"
		"ask_about_lumi": return "il te pose une question sur toi" + ((" (« %s »)" % tg) if tg != "" else "")
		"preference":
			return "il te dit qu'il %s « %s »" % ["n'aime pas" if str(sl.get("liked", "")) == "non" else "aime", tg] if tg != "" else "il te parle de ce qu'il aime"
		"owner_mood":
			return "il te dit comment il se sent" + ((" (« %s »)" % str(sl["word"])) if sl.has("word") else "")
		"teach_name": return "il t'apprend un nom : « %s »" % str(nlu.get("name", ""))
		"teach_place": return "il t'apprend le nom d'un endroit : « %s »" % str(sl.get("name", ""))
		"teach_word": return "il t'explique le mot « %s »" % str(sl.get("word", ""))
		"owner_name": return "il te dit son prénom : %s" % str(nlu.get("name", ""))
		"praise": return "il te félicite"
		"scold": return "il te gronde"
		"affection": return "il te montre de la tendresse"
		"greeting": return "il te salue"
		"farewell": return "il te dit au revoir"
		"how_are_you": return "il te demande comment tu vas"
		"whats_up": return "il te demande ce que tu fais"
		"memory_question": return "il te demande si tu te souviens de quelque chose"
		"question": return "il te pose une question"
	return ""


## Intention utilisée par le repli (FallbackTalk ne connaît que les intentions de Nlu).
static func fallback_intent(nlu: Dictionary) -> String:
	var it := str(nlu.get("intent", "unknown"))
	if it in Nlu.INTENTS:
		return it
	match it:
		"ask_about_lumi":
			return "question"
		"teach_place", "teach_word":
			return "teach_name"
	return "unknown"


static func _same_word(a: String, b: String) -> bool:
	if a == b:
		return true
	return _sing(a) == _sing(b) and _sing(a).length() >= 3


static func _sing(w: String) -> String:
	return w.left(-1) if w.length() > 3 and (w.ends_with("s") or w.ends_with("x")) else w


static func _num(v: Variant, fallback: float) -> float:
	if v is float or v is int:
		return float(v)
	if v is String and str(v).is_valid_float():
		return str(v).to_float()
	return fallback


## Article écrit juste avant le nom enseigné (« une libellule » -> « une »), "" sinon.
static func _article_before(text: String, name: String) -> String:
	var toks := Nlu.tokenize(text)
	var nt := DialogueUtil.fold(name).split(" ", false)
	if nt.is_empty():
		return ""
	for i in range(1, toks.size()):
		if _same_word(str(toks[i]["t"]), nt[0]) and str(toks[i - 1]["t"]) in Nlu.ARTICLES:
			return str(toks[i - 1]["t"])
	return ""


## Prénom plausible : 1 à 3 mots de lettres, pas un mot courant ; « camille » -> « Camille ».
static func _owner_name(n: String) -> String:
	var words := n.strip_edges().split(" ", false)
	if words.is_empty() or words.size() > 3:
		return ""
	for w in words:
		if w.length() > 20 or Nlu.NAME_STOP.has(DialogueUtil.fold(w)):
			return ""
		for ch in w:
			if not (ch.to_lower() != ch.to_upper() or ch in "-'’"):
				return ""
	return Nlu._title_case(n.strip_edges())
