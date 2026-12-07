class_name SnapshotView
extends RefCounted
## Lecture tolérante de l'instantané de l'esprit (Mind.get_snapshot()).
##
## Le format exact appartient à l'esprit : ce module accepte plusieurs noms de clés (anglais
## ou français), des valeurs simples ou des dictionnaires {value|intensity|level}, et ignore ce
## qu'il ne comprend pas. Il ne fabrique rien : une information absente reste absente.

## clé canonique -> [alias…], [nom, adjectif]
const EMOTIONS := {
	"joy": [["joy", "joie", "happiness", "bonheur"], ["de la joie", "joyeux"]],
	"sadness": [["sadness", "tristesse", "sad"], ["de la tristesse", "triste"]],
	"surprise": [["surprise", "surpris"], ["de la surprise", "surpris"]],
	"curiosity": [["curiosity", "curiosite", "interest"], ["de la curiosité", "curieux"]],
	"frustration": [["frustration", "anger", "colere"], ["de la frustration", "agacé"]],
	"calm": [["calm", "calme", "serenity", "serenite"], ["du calme", "calme"]],
	"excitement": [["excitement", "excitation"], ["de l'excitation", "tout excité"]],
	"attachment": [["attachment", "attachement", "affection"], ["de l'attachement pour ton propriétaire", "attaché à toi"]],
	"fatigue": [["fatigue", "tiredness", "sleepiness"], ["de la fatigue", "fatigué"]],
	"fear": [["fear", "peur", "anxiety", "inquietude"], ["un peu de peur", "inquiet"]],
	"boredom": [["boredom", "ennui"], ["de l'ennui", "un peu ennuyé"]],
	"loneliness": [["loneliness", "solitude"], ["de la solitude", "un peu seul"]],
	"pride": [["pride", "fierte"], ["de la fierté", "fier"]],
}
## besoin canonique -> [alias directs (1 = satisfait)], [alias inversés (1 = manque)]
const NEEDS := {
	"energy": [["energy", "energie", "rest", "repos"], ["fatigue", "tiredness", "sleepiness"]],
	"satiety": [["satiety", "satiete", "food", "nourriture", "fullness"], ["hunger", "faim"]],
	"comfort": [["comfort", "confort", "dryness"], ["wet", "wetness", "mouille", "discomfort"]],
	"social": [["social", "lien_social", "company", "compagnie", "bond"], ["loneliness", "solitude"]],
	"stimulation": [["stimulation", "novelty", "nouveaute", "fun"], ["boredom", "ennui"]],
}
## Traits de personnalité : clé -> [mot si élevé, mot si bas]
const TRAITS := {
	"curiosity": ["curieux", "prudent devant la nouveauté"], "curiosite": ["curieux", "prudent devant la nouveauté"],
	"boldness": ["audacieux", "timide"], "courage": ["courageux", "timide"], "bravery": ["courageux", "timide"],
	"shyness": ["timide", "hardi"], "timidite": ["timide", "hardi"],
	"sociability": ["sociable", "réservé"], "sociabilite": ["sociable", "réservé"], "extraversion": ["expansif", "réservé"],
	"playfulness": ["joueur", "sérieux"], "espieglerie": ["joueur", "sérieux"],
	"calmness": ["calme", "vif"], "calm": ["calme", "vif"], "serenity": ["serein", "nerveux"],
	"patience": ["patient", "impatient"], "gentleness": ["doux", "brusque"], "douceur": ["doux", "brusque"],
	"greed": ["gourmand", "peu gourmand"], "gourmandise": ["gourmand", "peu gourmand"],
	"energy": ["énergique", "paisible"], "activity": ["actif", "paisible"],
	"neuroticism": ["inquiet", "serein"], "anxiety": ["inquiet", "serein"],
	"openness": ["ouvert à la nouveauté", "attaché à ses habitudes"],
	"agreeableness": ["gentil", "têtu"], "affection": ["affectueux", "indépendant"],
	"persistence": ["persévérant", "vite découragé"], "perseverance": ["persévérant", "vite découragé"],
}
## Types d'activité (sous-chaîne) -> infinitif.
const ACTIVITIES := [
	["sleep", "dormir"], ["dorm", "dormir"], ["nap", "faire une sieste"], ["rest", "se reposer"],
	["repos", "se reposer"], ["eat", "manger"], ["mang", "manger"], ["drink", "boire"],
	["explor", "explorer"], ["frontier", "explorer"], ["exam", "examiner quelque chose"],
	["inspect", "examiner quelque chose"], ["experi", "faire une expérience"],
	["jump", "s'entraîner à sauter"], ["saut", "s'entraîner à sauter"],
	["practice", "s'entraîner"], ["train", "s'entraîner"], ["play", "jouer"], ["jou", "jouer"],
	["dry", "se sécher"], ["sech", "se sécher"], ["owner", "venir vers toi"],
	["proprio", "venir vers toi"], ["social", "venir vers toi"], ["wander", "flâner"],
	["flan", "flâner"], ["observ", "observer"], ["watch", "observer"], ["look", "regarder autour"],
	["resume", "reprendre ce que tu faisais"], ["go_place", "aller dans un endroit aimé"],
	["visit", "aller dans un endroit aimé"], ["idle", "se reposer un peu"],
]
## Lieux connus (sous-chaîne) -> locution.
const PLACES := [
	["nest", "dans le nid"], ["nid", "dans le nid"], ["meadow", "dans la prairie"],
	["prairie", "dans la prairie"], ["wood", "dans le petit bois"], ["bois", "dans le petit bois"],
	["forest", "dans le petit bois"], ["foret", "dans le petit bois"], ["pond", "près de l'étang"],
	["etang", "près de l'étang"], ["beach", "sur la plage"], ["plage", "sur la plage"],
	["brook", "près du ruisseau"], ["stream", "près du ruisseau"], ["ruisseau", "près du ruisseau"],
	["bridge", "sur le pont"], ["pont", "sur le pont"], ["ford", "au gué"], ["gue", "au gué"],
	["garden", "dans le jardin"], ["jardin", "dans le jardin"], ["hill", "sur la colline"],
	["colline", "sur la colline"], ["swing", "près de la balançoire"],
	["balancoire", "près de la balançoire"], ["tree", "près du grand arbre"],
	["arbre", "près du grand arbre"],
]
const PREPOSITIONS := ["pres", "dans", "sur", "au", "a", "vers", "sous", "devant", "derriere", "entre", "le long"]


static func _num(v: Variant) -> float:
	if v is float or v is int:
		return float(v)
	if v is Dictionary:
		for k in ["value", "intensity", "level", "v"]:
			if v.has(k) and (v[k] is float or v[k] is int):
				return float(v[k])
	return NAN


static func _first(s: Dictionary, keys: Array) -> Variant:
	for k in keys:
		if s.has(k) and s[k] != null:
			return s[k]
	return null


static func _text_of(v: Variant, max_chars := 100) -> String:
	if v is String or v is StringName:
		return DialogueUtil.clean_line(str(v), max_chars)
	if v is Dictionary:
		for k in ["text", "summary", "description", "desc", "label", "name", "what", "title"]:
			if v.has(k) and (v[k] is String or v[k] is StringName) and str(v[k]).strip_edges() != "":
				return DialogueUtil.clean_line(str(v[k]), max_chars)
	return ""


static func _dict(s: Dictionary, keys: Array) -> Dictionary:
	var v: Variant = _first(s, keys)
	return v if v is Dictionary else {}


# --- Émotions et besoins -----------------------------------------------------------------------

## Émotions reconnues : clé canonique -> intensité 0..1.
static func emotions(s: Dictionary) -> Dictionary:
	var src := _dict(s, ["emotions", "emotion", "mood", "feelings", "affect"])
	var out := {}
	for raw_key in src:
		var key := DialogueUtil.fold(str(raw_key))
		var level := _num(src[raw_key])
		if is_nan(level):
			continue
		for canon in EMOTIONS:
			if key in EMOTIONS[canon][0]:
				out[canon] = clampf(level, 0.0, 1.0)
	return out


## [[clé, intensité], …] des émotions les plus fortes (au-dessus de min_level).
static func dominant_emotions(s: Dictionary, n := 2, min_level := 0.3) -> Array:
	var e := emotions(s)
	var arr: Array = []
	for k in e:
		if e[k] >= min_level and k != "attachment":
			arr.append([k, e[k]])
	arr.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	return arr.slice(0, n)


static func emotion_noun(key: String) -> String:
	return str(EMOTIONS.get(key, [[], ["", ""]])[1][0])


static func emotion_adj(key: String) -> String:
	return str(EMOTIONS.get(key, [[], ["", ""]])[1][1])


static func intensity_word(level: float) -> String:
	if level >= 0.75:
		return "très"
	if level >= 0.5:
		return ""
	return "un peu"


## « très curieux », « un peu fatigué » (première ou deuxième personne indifférente).
static func feeling_phrase(s: Dictionary) -> String:
	var dom := dominant_emotions(s, 2)
	var parts: Array[String] = []
	for d in dom:
		var w := intensity_word(float(d[1]))
		parts.append(("%s %s" % [w, emotion_adj(d[0])]).strip_edges())
	return " et ".join(parts)


## Besoins : clé canonique -> satisfaction 0..1 (1 = comblé).
static func needs(s: Dictionary) -> Dictionary:
	var src := _dict(s, ["needs", "besoins", "drives"])
	var out := {}
	for raw_key in src:
		var key := DialogueUtil.fold(str(raw_key))
		var level := _num(src[raw_key])
		if is_nan(level):
			continue
		for canon in NEEDS:
			if key in NEEDS[canon][0]:
				out[canon] = clampf(level, 0.0, 1.0)
			elif key in NEEDS[canon][1]:
				out[canon] = clampf(1.0 - level, 0.0, 1.0)
	return out


## Phrases sur les besoins pressants (satisfaction < 0.35), la plus urgente d'abord.
static func need_phrases(s: Dictionary, first_person: bool) -> Array[String]:
	var nd := needs(s)
	var urgent: Array = []
	for k in nd:
		if nd[k] < 0.35:
			urgent.append([k, nd[k]])
	urgent.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
	var out: Array[String] = []
	for u in urgent:
		var deg := "très" if u[1] < 0.15 else "un peu"
		match u[0]:
			"energy":
				out.append(("je suis %s fatigué" if first_person else "tu es %s fatigué") % deg)
			"satiety":
				out.append(("j'ai %s faim" if first_person else "tu as %s faim") % deg)
			"comfort":
				out.append("je ne suis pas très à l'aise" if first_person else "tu n'es pas très à l'aise")
			"social":
				out.append("j'ai envie de compagnie" if first_person else "tu as envie de compagnie")
			"stimulation":
				out.append("je m'ennuie un peu" if first_person else "tu t'ennuies un peu")
	return out


static func is_sleepy(s: Dictionary) -> bool:
	var e := emotions(s)
	var nd := needs(s)
	return float(e.get("fatigue", 0.0)) > 0.6 or float(nd.get("energy", 1.0)) < 0.25 or is_sleeping(s)


static func is_sleeping(s: Dictionary) -> bool:
	for k in ["sleeping", "asleep", "endormi"]:
		if s.get(k) is bool and s[k]:
			return true
	var pose: Variant = _first(s, ["pose", "posture"])
	if pose is String and pose == "sleep":
		return true
	var act := DialogueUtil.fold(_activity_type(s))
	return act.contains("sleep") or act.contains("dorm")


## Valence −1..1 (directe si fournie, sinon joie − tristesse).
static func valence(s: Dictionary) -> float:
	for src in [s, _dict(s, ["emotions", "mood"])]:
		var v: Variant = (src as Dictionary).get("valence")
		if v is float or v is int:
			return clampf(float(v), -1.0, 1.0)
	var e := emotions(s)
	return clampf(float(e.get("joy", 0.0)) - float(e.get("sadness", 0.0)) - 0.5 * float(e.get("frustration", 0.0)), -1.0, 1.0)


static func attachment(s: Dictionary) -> float:
	return float(emotions(s).get("attachment", 0.0))


# --- Activité, lieu, propriétaire ----------------------------------------------------------------

static func _activity_value(s: Dictionary) -> Variant:
	return _first(s, ["intention", "current_intention", "activity", "current_activity", "action",
		"doing", "current_option", "option", "goal"])


static func _activity_type(s: Dictionary) -> String:
	var v: Variant = _activity_value(s)
	if v is String or v is StringName:
		return str(v)
	if v is Dictionary:
		for k in ["type", "kind", "option", "verb", "name", "label", "id"]:
			if v.has(k) and (v[k] is String or v[k] is StringName):
				return str(v[k])
	return ""


## Activité en cours à l'infinitif (« observer la grenouille »), "" si inconnue.
static func activity(s: Dictionary) -> String:
	var v: Variant = _activity_value(s)
	if v is Dictionary:
		for k in ["label_fr", "description", "label", "text"]:
			if v.has(k) and v[k] is String:
				var lab := DialogueUtil.clean_line(str(v[k]), 60)
				if lab.contains(" ") and _is_plain_text(lab):
					return lab.left(1).to_lower() + lab.substr(1)
	var t := DialogueUtil.fold(_activity_type(s))
	if t == "":
		return ""
	if t.contains(" ") and _is_plain_text(t):
		return DialogueUtil.clean_line(_activity_type(s), 60)
	for pair in ACTIVITIES:
		if t.contains(pair[0]):
			var verb: String = pair[1]
			var target := _target_text(v)
			if target != "" and verb in ["observer", "regarder autour", "manger", "explorer"]:
				return (verb.replace(" autour", "") + " " + target).strip_edges()
			return verb
	return ""


static func _target_text(v: Variant) -> String:
	if not v is Dictionary:
		return ""
	var t := _text_of(_first(v, ["target_name", "target", "object", "concept"]), 40)
	var f := DialogueUtil.fold(t)
	for art in ["le ", "la ", "l'", "les ", "un ", "une ", "des ", "du "]:
		if f.begins_with(art):
			return t
	return ""


static func _is_plain_text(t: String) -> bool:
	for ch in t:
		if ch in "_:#/\\{}[]<>=|@$%^&*":
			return false
	return true


## Lieu (« près de l'étang »), "" si inconnu.
static func place(s: Dictionary) -> String:
	var v: Variant = _first(s, ["place", "location", "where", "zone", "area", "lieu", "place_name"])
	var t := _text_of(v, 50)
	if t == "":
		return ""
	var f := DialogueUtil.fold(t)
	for p in PREPOSITIONS:
		if f.begins_with(p + " "):
			return t
	for pair in PLACES:
		if f.contains(pair[0]):
			return pair[1]
	return "à l'endroit « %s »" % t if _is_plain_text(t) else ""


static func owner_name(s: Dictionary) -> String:
	var v: Variant = _first(s, ["owner_name", "owner"])
	if v == null:
		v = _dict(s, ["social"]).get("owner_name")
	var t := _text_of(v, 40)
	return t if _is_plain_text(t) else ""


## Noms appris (au plus n).
static func known_names(s: Dictionary, n := 12) -> Array[String]:
	var out: Array[String] = []
	var v: Variant = _first(s, ["known_names", "names", "learned_names", "vocabulary", "noms"])
	if v == null:
		var know := _dict(s, ["knowledge", "connaissances"])
		v = _first(know, ["names", "known_names", "concepts"])
	if v == null:
		v = _first(s, ["concepts"])
	var items: Array = []
	if v is Dictionary:
		items = v.keys()
	elif v is Array:
		items = v
	for it in items:
		var t := _text_of(it, 30)
		if it is Dictionary and (it as Dictionary).has("name"):
			t = _text_of(it["name"], 30)
		if t != "" and _is_plain_text(t) and not t in out:
			out.append(t)
		if out.size() >= n:
			break
	return out


static func _text_list(s: Dictionary, keys: Array, n: int, max_chars := 100) -> Array[String]:
	var out: Array[String] = []
	var v: Variant = _first(s, keys)
	if v is String and v != "":
		v = [v]
	if not v is Array:
		return out
	for it in v:
		var t := _text_of(it, max_chars)
		if t != "" and not t in out:
			out.append(t)
	return out.slice(maxi(0, out.size() - n))


## Événements marquants récents (les plus récents à la fin).
static func recent_events(s: Dictionary, n := 3) -> Array[String]:
	return _text_list(s, ["recent_events", "events", "highlights", "last_events", "memorable"], n)


static func discoveries(s: Dictionary, n := 2) -> Array[String]:
	return _text_list(s, ["recent_discoveries", "discoveries", "new_concepts", "last_discovery"], n, 60)


static func goals(s: Dictionary, n := 2) -> Array[String]:
	return _text_list(s, ["goals", "objectives", "objectifs", "desires"], n, 60)


## Mots de personnalité (« très curieux », « plutôt timide »).
static func personality_words(s: Dictionary) -> Array[String]:
	var src := _dict(s, ["personality", "traits", "temperament", "character"])
	if src.has("traits") and src["traits"] is Dictionary:
		src = src["traits"]
	var out: Array[String] = []
	for raw_key in src:
		var key := DialogueUtil.fold(str(raw_key))
		var level := _num(src[raw_key])
		if is_nan(level) or not TRAITS.has(key):
			continue
		var words: Array = TRAITS[key]
		if level >= 0.75:
			out.append("très " + str(words[0]))
		elif level >= 0.58:
			out.append("plutôt " + str(words[0]))
		elif level <= 0.25:
			out.append(str(words[1]))
		elif level <= 0.42:
			out.append("un peu " + str(words[1]))
	return out


static func hours(s: Dictionary) -> float:
	var h: Variant = _first(s, ["hour", "hours", "time_of_day"])
	if h is float or h is int:
		return float(h)
	return DialogueUtil.world_hours()


static func age_days(s: Dictionary) -> float:
	var a: Variant = _first(s, ["age_days", "age"])
	return float(a) if (a is float or a is int) else -1.0
