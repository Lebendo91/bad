class_name Semantic
extends RefCounted
## Connaissances sémantiques par concept, tirées UNIQUEMENT des expériences : pour chaque verbe,
## nombre d'essais, effets moyens (vecteur de 10 effets observés), réussites, événements observés
## (« sank », « floats »…) et raisons d'échec. Sert au dialogue (phrases simples : « les galets
## coulent ») et à la décision (récipients connus, nourriture, objets où l'on peut grimper).

const FORMAT := "lumi.semantic"
const VERSION := 1
const FX := 10
## Indices du vecteur d'effets (ordre de WorldRules.Fx).
const MOVED := 0
const SOUND := 1
const LIGHT := 2
const SMELL := 3
const TASTE := 4
const NUTRITION := 5
const HARDNESS := 6
const TRANSFORMED := 7
const WET := 8
const ACHIEVED := 9
const MIN_N := 2              ## essais avant d'énoncer un fait

var data := {}                ## concept (int) -> {verbe -> {n, sum: PackedFloat32Array, ok, events: {}, fails: {}}}
var heights := {}             ## concept (int) -> [somme des hauteurs de dessus mesurées, n]


func record(cid: int, verb: String, v: PackedFloat32Array, events: Array, fail: String) -> void:
	if cid < 0 or verb == "":
		return
	var per: Dictionary = data.get_or_add(cid, {})
	if not per.has(verb):
		var s := PackedFloat32Array()
		s.resize(FX)
		per[verb] = {"n": 0, "sum": s, "ok": 0, "events": {}, "fails": {}}
	var st: Dictionary = per[verb]
	st["n"] = int(st["n"]) + 1
	var sum: PackedFloat32Array = st["sum"]
	for i in mini(FX, v.size()):
		sum[i] += v[i]
	st["sum"] = sum
	if fail == "":
		st["ok"] = int(st["ok"]) + 1
	else:
		var f: Dictionary = st["fails"]
		f[fail] = int(f.get(fail, 0)) + 1
	var ev: Dictionary = st["events"]
	for e in events:
		ev[str(e)] = int(ev.get(str(e), 0)) + 1


## Hauteur du dessus d'un objet mesurée par un saut réussi (gain de hauteur à l'atterrissage).
func record_height(cid: int, h: float) -> void:
	if cid < 0:
		return
	var a: Array = heights.get_or_add(cid, [0.0, 0])
	a[0] = float(a[0]) + h
	a[1] = int(a[1]) + 1


func top_height(cid: int, fallback: float) -> float:
	var a: Array = heights.get(cid, [0.0, 0])
	return float(a[0]) / float(a[1]) if int(a[1]) > 0 else fallback


func count(cid: int, verb: String) -> int:
	return int(((data.get(cid, {}) as Dictionary).get(verb, {}) as Dictionary).get("n", 0))


func total(cid: int) -> int:
	var s := 0
	for st in (data.get(cid, {}) as Dictionary).values():
		s += int(st["n"])
	return s


## Effets moyens (vide si jamais essayé).
func mean(cid: int, verb: String) -> PackedFloat32Array:
	var st: Dictionary = (data.get(cid, {}) as Dictionary).get(verb, {})
	if st.is_empty() or int(st["n"]) == 0:
		return PackedFloat32Array()
	var out: PackedFloat32Array = (st["sum"] as PackedFloat32Array).duplicate()
	for i in out.size():
		out[i] /= float(st["n"])
	return out


func mean_fx(cid: int, verb: String, fx: int, fallback := 0.0) -> float:
	var m := mean(cid, verb)
	return m[fx] if m.size() > fx else fallback


func success_rate(cid: int, verb: String) -> float:
	var st: Dictionary = (data.get(cid, {}) as Dictionary).get(verb, {})
	return float(st["ok"]) / float(st["n"]) if not st.is_empty() and int(st["n"]) > 0 else -1.0


func event_rate(cid: int, verb: String, ev: String) -> float:
	var st: Dictionary = (data.get(cid, {}) as Dictionary).get(verb, {})
	if st.is_empty() or int(st["n"]) == 0:
		return 0.0
	return float((st["events"] as Dictionary).get(ev, 0)) / float(st["n"])


func top_fail(cid: int, verb: String) -> String:
	var st: Dictionary = (data.get(cid, {}) as Dictionary).get(verb, {})
	if st.is_empty():
		return ""
	var best := ""
	var bn := 0
	for f in st["fails"]:
		if int(st["fails"][f]) > bn:
			bn = int(st["fails"][f])
			best = str(f)
	return best


## Concepts qui ont déjà pu être remplis d'eau (récipients appris).
func containers() -> Array:
	var out := []
	for cid in data:
		if success_rate(cid, "fill") >= 0.5:
			out.append(cid)
	return out


## Concepts qu'on a déjà pu prendre en main.
func portables() -> Array:
	var out := []
	for cid in data:
		if success_rate(cid, "pick_up") >= 0.5:
			out.append(cid)
	return out


## 0..1 : on a pu s'asseoir dessus ou y atterrir en sautant.
func climbable(cid: int) -> float:
	var r := maxf(success_rate(cid, "sit_on"), 0.0)
	var a: Array = heights.get(cid, [0.0, 0])
	return maxf(r, 1.0 if int(a[1]) > 0 else 0.0)


## Concepts nourrissants connus (nutrition moyenne observée en goûtant).
func foods(min_nutrition := 0.15) -> Array:
	var out := []
	for cid in data:
		if count(cid, "eat") > 0 and mean_fx(cid, "eat", NUTRITION) >= min_nutrition:
			out.append(cid)
	return out


## Les concepts absorbés (fusion dans ConceptLearner) rejoignent leur survivant.
func merge_ids(resolve: Callable) -> void:
	for cid in data.keys():
		var to := int(resolve.call(cid))
		if to == cid or to < 0:
			continue
		var src: Dictionary = data[cid]
		var dst: Dictionary = data.get_or_add(to, {})
		for verb in src:
			if not dst.has(verb):
				dst[verb] = src[verb]
				continue
			var a: Dictionary = dst[verb]
			var b: Dictionary = src[verb]
			a["n"] = int(a["n"]) + int(b["n"])
			a["ok"] = int(a["ok"]) + int(b["ok"])
			var sa: PackedFloat32Array = a["sum"]
			var sb: PackedFloat32Array = b["sum"]
			for i in mini(sa.size(), sb.size()):
				sa[i] += sb[i]
			a["sum"] = sa
			for k in ["events", "fails"]:
				for e in b[k]:
					a[k][e] = int(a[k].get(e, 0)) + int(b[k][e])
		data.erase(cid)
	for cid in heights.keys():
		var to := int(resolve.call(cid))
		if to != cid and to >= 0:
			var a: Array = heights.get_or_add(to, [0.0, 0])
			a[0] = float(a[0]) + float(heights[cid][0])
			a[1] = int(a[1]) + int(heights[cid][1])
			heights.erase(cid)


# --- Phrases ------------------------------------------------------------------------------------

## Faits simples sur un concept ; label = groupe nominal pluriel (« les galets »).
func facts(cid: int, label: String, max_n := 6) -> Array:
	var out := []
	var per: Dictionary = data.get(cid, {})
	var ok := func(verb: String) -> bool: return count(cid, verb) >= MIN_N
	if ok.call("throw") or ok.call("drop"):
		var sank := maxf(event_rate(cid, "throw", "sank"), event_rate(cid, "drop", "sank"))
		var floats := maxf(event_rate(cid, "throw", "floats"), event_rate(cid, "drop", "floats"))
		if sank >= 0.5:
			out.append("%s coulent" % label)
		elif floats >= 0.5:
			out.append("%s flottent" % label)
	if ok.call("eat"):
		if top_fail(cid, "eat") == "pas comestible" and success_rate(cid, "eat") < 0.5:
			out.append("%s ne se mangent pas" % label)
		elif top_fail(cid, "eat") == "trop dur" and success_rate(cid, "eat") < 0.5:
			out.append("%s sont trop durs pour être mangés" % label)
		else:
			if mean_fx(cid, "eat", NUTRITION) >= 0.15:
				out.append("%s se mangent" % label)
			var taste := mean_fx(cid, "eat", TASTE)
			if taste >= 0.3:
				out.append("%s ont bon goût" % label)
			elif taste <= -0.3:
				out.append("%s ont mauvais goût" % label)
	if ok.call("sniff"):
		var sm := mean_fx(cid, "sniff", SMELL)
		if sm >= 0.3:
			out.append("%s sentent bon" % label)
		elif sm <= -0.3:
			out.append("%s sentent mauvais" % label)
	if ok.call("pick_up"):
		var f := top_fail(cid, "pick_up")
		if success_rate(cid, "pick_up") >= 0.6:
			out.append("on peut porter %s" % label)
		elif f == "trop lourd":
			out.append("%s sont trop lourds pour moi" % label)
		elif f == "enraciné":
			out.append("%s tiennent au sol" % label)
	if count(cid, "fill") >= 1 and success_rate(cid, "fill") >= 0.5:
		out.append("on peut remplir %s d'eau" % label)
	if count(cid, "pour") >= 1 and event_rate(cid, "pour", "bloomed") >= 0.5:
		out.append("l'eau fait fleurir %s" % label)
	if ok.call("shake") and (event_rate(cid, "shake", "fruit_fell") + event_rate(cid, "shake", "cone_fell")) >= 0.3:
		out.append("quand on secoue %s, quelque chose tombe" % label)
	var fled := 0.0
	for verb in ["touch", "push", "pick_up", "sniff"]:
		fled = maxf(fled, event_rate(cid, verb, "fled") if count(cid, verb) >= 1 else 0.0)
	if fled >= 0.5:
		out.append("%s s'enfuient quand on s'approche" % label)
	if ok.call("touch"):
		if mean_fx(cid, "touch", LIGHT) >= 0.4:
			out.append("%s s'allument quand on les touche" % label)
		var hd := mean_fx(cid, "touch", HARDNESS)
		if hd >= 0.65:
			out.append("%s sont durs" % label)
		elif hd <= 0.2 and success_rate(cid, "touch") >= 0.5:
			out.append("%s sont doux" % label)
	if ok.call("push"):
		if mean_fx(cid, "push", MOVED) >= 0.4:
			out.append("%s bougent quand on les pousse" % label)
		elif top_fail(cid, "push") == "immobile":
			out.append("%s ne bougent pas quand on les pousse" % label)
	if count(cid, "sit_on") >= 1 and success_rate(cid, "sit_on") >= 0.5:
		out.append("on peut s'asseoir sur %s" % label)
	if count(cid, "jump_into") >= 1 and event_rate(cid, "jump_into", "scatter") >= 0.5:
		out.append("sauter dans %s les fait voler" % label)
	for verb in per:
		if out.size() >= max_n:
			break
		if count(cid, verb) >= MIN_N and mean_fx(cid, verb, SOUND) >= 0.45 and not ("%s font du bruit" % label) in out:
			out.append("%s font du bruit" % label)
	return out.slice(0, max_n)


## Groupe nominal pluriel d'un concept : « les galets » (nom appris) ou une description de son
## apparence (« les petites choses rouges et rondes »).
static func label_for(name: String, proto: PackedFloat32Array) -> String:
	if name.strip_edges() != "":
		return "les " + plural(name.strip_edges())
	return describe(proto)


static func plural(word: String) -> String:
	var w := word.strip_edges()
	if w == "" or w.ends_with("s") or w.ends_with("x") or w.ends_with("z"):
		return w
	if w.ends_with("au") or w.ends_with("eu"):
		return w + "x"
	if w.ends_with("al") and w.length() > 3:
		return w.left(w.length() - 2) + "aux"
	return w + "s"


static func describe(f: PackedFloat32Array, many := true) -> String:
	var noun := "choses" if many else "chose"
	if f.size() < 14:
		return "les choses" if many else "cette chose"
	var col := color_word(Color(f[0], f[1], f[2]), many)
	var out := "les " if many else "cette "
	if f[6] < 0.3:
		out += "petites " if many else "petite "
	elif f[6] > 0.72:
		out += "grandes " if many else "grande "
	out += noun + " " + col
	if f[13] > 0.4:
		return out + (" qui luisent" if many else " qui luit")
	var shape := ""
	if f[10] > 0.6:
		shape = "duveteuse"
	elif f[7] > 0.6:
		shape = "ronde"
	elif f[8] > 0.6:
		shape = "allongée"
	elif f[9] > 0.6:
		shape = "plate"
	if shape == "":
		return out
	return out + " et " + shape + ("s" if many else "")


## Groupe nominal singulier (« ce galet », « cette pomme », « cette petite chose rouge »).
## gender : "f", "m" ou "" (inconnu : masculin).
static func label_one(name: String, proto: PackedFloat32Array, gender := "") -> String:
	var n := name.strip_edges()
	if n == "":
		return describe(proto, false)
	if gender == "f":
		return "cette " + n
	if n.left(1).to_lower() in ["a", "e", "i", "o", "u", "y", "h", "é", "è", "ê", "â", "î", "ô", "û"]:
		return "cet " + n
	return "ce " + n


static func color_word(c: Color, many := true) -> String:
	var w := _color_base(c)
	if many and not w.ends_with("s") and w != "orange":
		return w + "s"
	return w


static func _color_base(c: Color) -> String:
	var v := c.v
	if v < 0.18:
		return "noire"
	if c.s < 0.15:
		return "blanche" if v > 0.8 else "grise"
	var h := c.h * 360.0
	if h < 15.0 or h >= 345.0:
		return "brune" if v < 0.4 else "rouge"
	if h < 45.0:
		return "brune" if v < 0.6 else "orange"
	if h < 70.0:
		return "jaune"
	if h < 165.0:
		return "verte"
	if h < 255.0:
		return "bleue"
	if h < 300.0:
		return "violette"
	return "rose"


func to_dict() -> Dictionary:
	var out := {}
	for cid in data:
		var per := {}
		for verb in data[cid]:
			var st: Dictionary = data[cid][verb]
			per[verb] = {"n": st["n"], "ok": st["ok"], "sum": Array(st["sum"]), "events": st["events"].duplicate(),
				"fails": st["fails"].duplicate()}
		out[str(cid)] = per
	var h := {}
	for cid in heights:
		h[str(cid)] = heights[cid].duplicate()
	return {"format": FORMAT, "version": VERSION, "data": out, "heights": h}


func from_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	data.clear()
	heights.clear()
	var src: Dictionary = d.get("data", {})
	for k in src:
		var per := {}
		for verb in src[k]:
			var st: Dictionary = src[k][verb]
			per[str(verb)] = {"n": int(st.get("n", 0)), "ok": int(st.get("ok", 0)),
				"sum": PackedFloat32Array(st.get("sum", [])), "events": (st.get("events", {}) as Dictionary).duplicate(),
				"fails": (st.get("fails", {}) as Dictionary).duplicate()}
		data[int(k)] = per
	var hs: Dictionary = d.get("heights", {})
	for k in hs:
		heights[int(k)] = [float(hs[k][0]), int(hs[k][1])]
	return true
