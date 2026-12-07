class_name FallbackTalk
extends RefCounted
## Réponses sans modèle de langage : courtes, variées, tirées de l'intention et de l'état réel.
##
## Chaque gabarit déclare les faits dont il a besoin ; il n'est choisi que si ces faits existent
## dans l'instantané (rien n'est inventé). Les derniers gabarits utilisés sont évités.
## L'absence de modèle est signalée une seule fois, gentiment.

const RECENT_MAX := 8

## intention -> [[identifiant, texte, conditions…], …]
## Variables : {o} (« , Paul » ou ""), {owner}, {feeling}, {need}, {Need}, {activity},
## {place}, {discovery}, {name}, {Name}, {art_name}, {Art_name}, {memory}, {clock}.
const TEMPLATES := {
	"greeting": [
		["g1", "Bonjour{o} !"], ["g2", "Coucou{o} ! Je suis content de te voir.", "happy"],
		["g3", "Oh, te voilà{o} !"], ["g4", "Salut{o} ! J'étais en train de {activity}.", "activity"],
		["g5", "Bonsoir{o} !", "evening"], ["g6", "Coucou ! J'ai découvert {discovery} tout à l'heure.", "discovery"],
		["g7", "Mmh… bonjour{o}. Je somnolais.", "sleepy"], ["g8", "Bonjour ! Tu m'as manqué.", "attached"],
	],
	"farewell": [
		["f1", "Au revoir{o} ! Reviens vite."], ["f2", "À bientôt ! Je vais continuer à explorer."],
		["f3", "Bonne nuit{o}.", "night"], ["f4", "À plus tard ! Je serai là."],
		["f5", "Au revoir… Tu vas me manquer.", "attached"], ["f6", "Salut{o} ! À tout à l'heure."],
	],
	"how_are_you": [
		["h1", "Je me sens {feeling}.", "feeling"], ["h2", "Ça va ! Je suis {feeling}.", "feeling", "happy"],
		["h3", "Plutôt bien. {Need}.", "need"], ["h4", "Bof… je suis {feeling}.", "feeling", "sad"],
		["h5", "Ça va, merci ! Et toi ?", "no_need"], ["h6", "Je suis {feeling}, et {need}.", "feeling", "need"],
		["h7", "Tout doux… {Need}.", "need"],
	],
	"whats_up": [
		["w1", "Je suis en train de {activity}.", "activity"],
		["w2", "J'étais en train de {activity}, {place}.", "activity", "place"],
		["w3", "J'ai découvert {discovery} tout à l'heure !", "discovery"],
		["w4", "Je suis {place}, je regarde autour de moi.", "place"],
		["w5", "Je dormais un peu…", "sleeping"], ["w6", "Je regarde autour de moi.", "no_activity"],
		["w7", "Pas grand-chose… je réfléchis à ce que je vais faire.", "no_activity"],
	],
	"teach_name": [
		["t1", "{Name} ! Je retiens."], ["t2", "Oh, {art_name}… Merci, je m'en souviendrai."],
		["t3", "{Art_name}. Je répète : {name} !"], ["t4", "D'accord, ça s'appelle {art_name}."],
		["t5", "{Art_name}… c'est un joli nom."],
	],
	"owner_name": [
		["o1", "Enchanté, {name} !"], ["o2", "{name}… Quel joli nom. Je le retiens."],
		["o3", "Bonjour {name} ! Je me souviendrai de ton nom."], ["o4", "{name} ! Ça sonne bien."],
	],
	"come_here": [
		["c1", "J'arrive !"], ["c2", "Oui, je viens !"], ["c3", "D'accord, j'arrive{o} !"],
		["c4", "Mmh… j'ai un peu sommeil, mais j'arrive.", "sleepy"],
	],
	"go_place": [["g1", "D'accord, j'y vais !"], ["g2", "Oui, j'y vais."], ["g3", "J'y vais, je regarde !"]],
	"approach": [["a1", "D'accord, je vais voir !"], ["a2", "J'y vais, je m'approche."]],
	"jump": [["j1", "Oui, je saute !"], ["j2", "D'accord, j'essaie de sauter !"]],
	"eat": [["e1", "D'accord, je regarde si je peux manger."], ["e2", "J'essaie de manger !"]],
	"look": [
		["l1", "Où ça ? Je regarde !"], ["l2", "Oh ? Qu'est-ce qu'il y a ?"],
		["l3", "Je regarde partout !"], ["l4", "Montre-moi, je cherche du regard."],
	],
	"praise": [
		["p1", "Merci ! Ça me fait plaisir."], ["p2", "Hihi, merci{o} !"], ["p3", "C'est gentil !"],
		["p4", "Oh, merci… je suis tout content.", "happy"], ["p5", "Merci ! J'apprends encore, tu sais."],
	],
	"scold": [
		["s1", "Oh… pardon."], ["s2", "D'accord… je vais faire attention."],
		["s3", "Je ne voulais pas mal faire…"], ["s4", "Pardon{o}. Je comprends."],
	],
	"memory_question": [
		["m1", "Je me souviens… {memory}", "memory"], ["m2", "Oui ! {memory}", "memory"],
		["m3", "Hmm… je ne m'en souviens pas. Ma mémoire est encore toute petite.", "no_memory"],
		["m4", "Je ne sais plus… tu me racontes ?", "no_memory"],
		["m5", "Je ne me souviens pas de ça, désolé.", "no_memory"],
	],
	"sleep": [
		["z1", "Oui… je suis fatigué. Bonne nuit{o}.", "sleepy"], ["z2", "Je n'ai pas encore sommeil…", "awake"],
		["z3", "D'accord, je vais me reposer un peu."], ["z4", "Encore un petit moment, s'il te plaît ?", "awake"],
	],
	"play": [
		["y1", "Oui, jouons !"], ["y2", "Oh oui ! À quoi on joue ?"], ["y3", "Jouer ? D'accord !"],
		["y4", "Je suis un peu fatigué… mais d'accord, un petit peu.", "sleepy"],
	],
	"affection": [
		["a1", "Moi aussi, je tiens à toi{o}.", "attached"], ["a2", "Oh… merci. C'est doux."],
		["a3", "C'est gentil{o}."], ["a4", "Ça me réchauffe le cœur."], ["a5", "Hihi… merci{o}."],
	],
	"question": [
		["q1", "Je ne sais pas…"], ["q2", "Bonne question ! Je ne sais pas encore."],
		["q3", "Hmm… je ne sais pas. Je suis encore petit."],
		["q4", "Je ne sais pas, mais j'aimerais bien le découvrir."],
	],
	"unknown": [
		["u1", "Hmm ?"], ["u2", "Je t'écoute."], ["u3", "Oh ?"],
		["u4", "Je ne comprends pas tout, mais j'aime quand tu me parles."], ["u5", "D'accord !"],
		["u6", "Hihi !", "positive"], ["u7", "Ça a l'air bien !", "positive"],
		["u8", "Oh… ça va ?", "negative"], ["u9", "Je suis là, tu sais.", "negative"],
	],
}

const NOTICE_MISSING := "Au fait, je n'ai pas de modèle de langage installé : je parle avec des mots simples."
const NOTICE_ERROR := "Mon modèle de langage ne répond pas pour l'instant, alors je parle avec des mots simples."

var rng := RandomNumberGenerator.new()
var notice_given := false
var _recent: Array[String] = []


func _init(seed_value := 0) -> void:
	rng.seed = seed_value if seed_value != 0 else int(Time.get_ticks_usec())


## nlu : résultat de Nlu.parse ; snapshot : Mind.get_snapshot() (ou {}) ;
## ctx : {owner_name, memories: Array[String], llm_status: "missing"|"error"|"disabled"|""}.
func reply(nlu: Dictionary, snapshot: Dictionary = {}, ctx: Dictionary = {}) -> String:
	var facts := _facts(nlu, snapshot, ctx)
	var intent := str(nlu.get("intent", "unknown"))
	var text := ""
	if intent == "question":
		text = _state_answer(nlu, snapshot, facts)
	if text == "":
		text = _pick(intent if TEMPLATES.has(intent) else "unknown", facts)
	if text == "":
		text = _pick("unknown", facts)
	var notice := take_notice(str(ctx.get("llm_status", "")))
	if notice != "":
		text += " " + notice
	return text


## Avis, une seule fois, que le modèle de langage manque ou ne répond pas ("" sinon).
## Le dialogue l'ajoute hors de Language.simplify : l'honnêteté passe avant le niveau de langage.
func take_notice(status: String) -> String:
	if notice_given or not status in ["missing", "error"]:
		return ""
	notice_given = true
	return NOTICE_MISSING if status == "missing" else NOTICE_ERROR


func _pick(intent: String, facts: Dictionary) -> String:
	var fresh: Array = []
	var any: Array = []
	for tpl in TEMPLATES[intent]:
		var ok := true
		for i in range(2, tpl.size()):
			if not facts.has(tpl[i]):
				ok = false
				break
		if not ok:
			continue
		any.append(tpl)
		if not str(tpl[0]) in _recent:
			fresh.append(tpl)
	var pool := fresh if fresh.size() > 0 else any
	if pool.is_empty():
		return ""
	var tpl: Array = pool[rng.randi_range(0, pool.size() - 1)]
	_recent.append(str(tpl[0]))
	if _recent.size() > RECENT_MAX:
		_recent.pop_front()
	return _fill(str(tpl[1]), facts)


func _fill(t: String, f: Dictionary) -> String:
	for k in f:
		if f[k] is String:
			t = t.replace("{%s}" % k, f[k])
	t = t.replace("{o}", "")
	return t


## Faits disponibles (clé présente = condition remplie).
func _facts(nlu: Dictionary, s: Dictionary, ctx: Dictionary) -> Dictionary:
	var f := {}
	var owner := str(ctx.get("owner_name", ""))
	if owner == "":
		owner = SnapshotView.owner_name(s)
	f["o"] = (", " + owner) if owner != "" else ""
	f["owner"] = owner
	var feeling := SnapshotView.feeling_phrase(s)
	if feeling != "":
		f["feeling"] = feeling
	var needs := SnapshotView.need_phrases(s, true)
	if needs.size() > 0:
		f["need"] = needs[0]
		f["Need"] = DialogueUtil.capitalize_first(needs[0])
	else:
		f["no_need"] = true
	var act := SnapshotView.activity(s)
	if act != "" and not SnapshotView.is_sleeping(s):
		f["activity"] = act
	else:
		f["no_activity"] = true
	var pl := SnapshotView.place(s)
	if pl != "":
		f["place"] = pl
	var disc := SnapshotView.discoveries(s, 1)
	if disc.size() > 0:
		f["discovery"] = disc[0]
	var v := SnapshotView.valence(s)
	if v > 0.15:
		f["happy"] = true
	elif v < -0.25:
		f["sad"] = true
	if SnapshotView.is_sleeping(s):
		f["sleeping"] = true
	if SnapshotView.is_sleepy(s):
		f["sleepy"] = true
	else:
		f["awake"] = true
	if SnapshotView.attachment(s) >= 0.55:
		f["attached"] = true
	var h := SnapshotView.hours(s)
	if h >= 18.0 or h < 5.0:
		f["evening"] = true
	if h >= 21.0 or h < 5.0:
		f["night"] = true
	f["clock"] = DialogueUtil.clock_text(h)
	var sent := float(nlu.get("sentiment", 0.0))
	if sent > 0.3:
		f["positive"] = true
	elif sent < -0.3:
		f["negative"] = true
	var mems: Array = ctx.get("memories", [])
	if mems.size() > 0 and str(mems[0]).strip_edges() != "":
		var m := DialogueUtil.clean_line(str(mems[0]), 140)
		if not m.ends_with(".") and not m.ends_with("!") and not m.ends_with("…"):
			m += "."
		f["memory"] = m
	else:
		f["no_memory"] = true
	var name := str(nlu.get("slots", {}).get("name", ""))
	if name != "":
		var art := str(nlu.get("slots", {}).get("article", ""))
		var art_name := name
		if art == "l":
			art_name = "l'" + name
		elif art != "":
			art_name = art + " " + name
		f["name"] = name
		f["Name"] = DialogueUtil.capitalize_first(name)
		f["art_name"] = art_name
		f["Art_name"] = DialogueUtil.capitalize_first(art_name)
	return f


## Réponses directes aux questions sur l'état (faim, fatigue, lieu, heure, identité).
func _state_answer(nlu: Dictionary, s: Dictionary, f: Dictionary) -> String:
	var n := " %s " % str(nlu.get("normalized", ""))
	var nd := SnapshotView.needs(s)
	if n.contains(" faim "):
		if not nd.has("satiety"):
			return ""
		return "Oui, j'ai un peu faim." if nd["satiety"] < 0.4 else "Non, ça va, je n'ai pas faim."
	if n.contains(" fatigue ") or n.contains(" sommeil "):
		if not nd.has("energy") and not SnapshotView.emotions(s).has("fatigue"):
			return ""
		return "Oui, je suis fatigué…" if SnapshotView.is_sleepy(s) else "Non, je suis en forme !"
	if n.contains(" heure "):
		return "Ici, il est %s." % f["clock"]
	if (n.contains(" ou ") and (n.contains(" es tu ") or n.contains(" tu es "))):
		return ("Je suis %s." % f["place"]) if f.has("place") else "Dans mon petit monde… je ne sais pas encore bien nommer cet endroit."
	if n.contains(" qui es tu ") or n.contains(" tu es qui ") or n.contains(" qui tu es "):
		return "Je suis Lumi, un petit être qui découvre son monde."
	if n.contains(" t appelles ") or n.contains(" ton nom "):
		return "Je m'appelle Lumi !"
	if n.contains(" humain ") or n.contains(" robot ") or n.contains(" vivant "):
		return "Je suis un petit être artificiel. Pas un humain !"
	if n.contains(" tu aimes ") or n.contains(" aimes tu "):
		return "Je ne sais pas encore… il faudra que j'essaie."
	return ""
