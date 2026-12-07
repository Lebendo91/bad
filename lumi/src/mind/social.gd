class_name Social
extends RefCounted
## Modèle du propriétaire : son nom, ce qu'il dit, sa bienveillance moyenne, ses requêtes
## (« viens », « regarde », « dors », « on joue »). Le propriétaire est « hors du monde » :
## Mind le représente par la position de la caméra (owner_view). L'attachement lui-même est
## l'émotion lente « attachment » (Emotions) ; ce module dit comment la nourrir.

const FORMAT := "lumi.social"
const VERSION := 1
## Requêtes : intention -> durée de validité (s)
const REQUEST_TTL := {"come_here": 60.0, "look": 20.0, "sleep": 180.0, "play": 90.0,
	"go_place": 240.0, "approach": 60.0, "jump": 60.0, "eat": 60.0}

var owner_name := ""
var messages := 0
var praises := 0
var scolds := 0
var kindness := 0.0           ## moyenne glissante du sentiment des messages (−1..1)
var last_message_t := -1.0
var owner_view := Vector3.INF ## position de la caméra, mise à jour par l'assemblage
var requests: Array = []      ## [{type, t, expires, text}]


## Traite un message. Renvoie les conséquences à appliquer par Mind :
## {sentiment, social, joy, sadness, excitement, attachment, surprise, request (type ou ""),
##  teach_name, owner_name, absent_s}.
func on_message(text: String, intent: Dictionary, t: float) -> Dictionary:
	var it := str(intent.get("intent", "unknown"))
	var all: Array = intent.get("intents", [it])
	var s := clampf(float(intent.get("sentiment", 0.0)), -1.0, 1.0)
	var absent := t - last_message_t if last_message_t >= 0.0 else -1.0
	messages += 1
	kindness = lerpf(kindness, s, 0.1)
	last_message_t = t
	var out := {"sentiment": s, "joy": 0.0, "sadness": 0.0, "excitement": 0.0, "attachment": 0.01,
		"surprise": 0.0, "request": "", "teach_name": "", "owner_name": "", "absent_s": absent}
	# Retour après une longue absence : une vraie joie, un peu d'excitation.
	if absent < 0.0 or absent > 1800.0:
		out["joy"] = 0.25
		out["excitement"] = 0.2
	if "praise" in all or it == "praise":
		praises += 1
		out["joy"] = float(out["joy"]) + 0.35
		out["attachment"] = 0.03
	if "affection" in all or it == "affection":
		out["joy"] = float(out["joy"]) + 0.2
		out["attachment"] = 0.04
	if "scold" in all or it == "scold":
		scolds += 1
		out["sadness"] = 0.15
	if it == "greeting":
		out["joy"] = float(out["joy"]) + 0.1
	if it == "farewell":
		out["sadness"] = float(out["sadness"]) + 0.05
	if it == "teach_name":
		out["teach_name"] = str(intent.get("name", "")).strip_edges()
		out["excitement"] = float(out["excitement"]) + 0.1
	if it == "owner_name":
		var n := str(intent.get("name", "")).strip_edges()
		if n != "":
			owner_name = n
			out["owner_name"] = n
			out["joy"] = float(out["joy"]) + 0.1
	for r in REQUEST_TTL:
		if r == it or r in all:
			add_request(r, t, text)
			if out["request"] == "":
				out["request"] = r
	if it == "play" or "play" in all:
		out["excitement"] = float(out["excitement"]) + 0.3
	return out


func add_request(type: String, t: float, text := "") -> void:
	requests = requests.filter(func(r: Dictionary) -> bool: return r["type"] != type)
	requests.append({"type": type, "t": t, "expires": t + float(REQUEST_TTL.get(type, 60.0)), "text": text.left(200)})


## Requête valide la plus récente ({} sinon). Les requêtes expirées sont oubliées.
func pending_request(t: float) -> Dictionary:
	requests = requests.filter(func(r: Dictionary) -> bool: return float(r["expires"]) > t)
	return requests[requests.size() - 1] if not requests.is_empty() else {}


func complete_request(type: String) -> void:
	requests = requests.filter(func(r: Dictionary) -> bool: return r["type"] != type)


func time_since_message(t: float) -> float:
	return t - last_message_t if last_message_t >= 0.0 else INF


func set_owner_view(pos: Vector3) -> void:
	owner_view = pos


func has_owner_view() -> bool:
	return owner_view != Vector3.INF


func as_dict() -> Dictionary:
	return {"owner_name": owner_name, "messages": messages, "praises": praises, "scolds": scolds,
		"kindness": snappedf(kindness, 0.001)}


func to_dict() -> Dictionary:
	var d := as_dict()
	d["format"] = FORMAT
	d["version"] = VERSION
	d["last_message_t"] = last_message_t
	d["requests"] = requests.duplicate(true)
	return d


func from_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	owner_name = str(d.get("owner_name", ""))
	messages = int(d.get("messages", 0))
	praises = int(d.get("praises", 0))
	scolds = int(d.get("scolds", 0))
	kindness = float(d.get("kindness", 0.0))
	last_message_t = float(d.get("last_message_t", -1.0))
	var r: Variant = d.get("requests", [])
	requests = (r as Array).duplicate(true) if r is Array else []
	return true
