class_name Features
extends RefCounted
## Encodage des percepts en vecteurs d'entrée pour l'apprentissage (fonctions pures).
##
## Entrée du modèle d'effets (32) = apparence (14) + verbe one-hot (13) + contexte (5).
## Aucune dépendance au monde : la liste des verbes est une copie de WorldRules.VERBS
## (même ordre, vérifié par les tests) et l'apparence suit le format de EntityFactory._look.

const VERSION := 1
const FORMAT := "lumi.features"

const APPEARANCE_DIM := 14
const VERB_DIM := 13
const CONTEXT_DIM := 5
const INPUT_DIM := APPEARANCE_DIM + VERB_DIM + CONTEXT_DIM   ## 32
const VERB_OFFSET := APPEARANCE_DIM                          ## 14
const CONTEXT_OFFSET := APPEARANCE_DIM + VERB_DIM            ## 27

## Même ordre que WorldRules.VERBS.
const VERBS := ["look", "sniff", "touch", "push", "pick_up", "drop", "throw", "eat", "shake", "sit_on", "jump_into", "fill", "pour"]
const APPEARANCE_NAMES := ["c1.r", "c1.g", "c1.b", "c2.r", "c2.g", "c2.b", "size", "round", "elong", "flat", "fuzzy", "shiny", "rooted", "glow"]
## Contexte : tient quelque chose, récipient plein, dans l'eau, près de l'eau, nuit.
const CONTEXT_KEYS := ["holding", "container_full", "in_water", "near_water", "night"]
const SHAPE_KEYS := ["round", "elong", "flat", "fuzzy", "shiny", "rooted", "glow"]

## Tailles (m) ramenées sur [0, 1] en échelle logarithmique : 3 cm -> 0, 3 m -> 1.
const SIZE_MIN := 0.03
const SIZE_MAX := 3.0


## Apparence (14) : c1.rgb, c2.rgb, taille normalisée, rondeur, élongation, planéité,
## aspect duveteux, brillance, enraciné, lueur. Toutes les valeurs dans [0, 1].
## Couleurs acceptées : Color, [r, g, b(, a)] ou texte hexadécimal. Clé absente -> 0.
static func appearance(look: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(APPEARANCE_DIM)
	var c1 := _color(look.get("c1"))
	var c2 := _color(look.get("c2"))
	out[0] = clampf(c1.r, 0.0, 1.0)
	out[1] = clampf(c1.g, 0.0, 1.0)
	out[2] = clampf(c1.b, 0.0, 1.0)
	out[3] = clampf(c2.r, 0.0, 1.0)
	out[4] = clampf(c2.g, 0.0, 1.0)
	out[5] = clampf(c2.b, 0.0, 1.0)
	out[6] = normalize_size(float(look.get("size", 0.0)))
	for k in SHAPE_KEYS.size():
		out[7 + k] = clampf(float(look.get(SHAPE_KEYS[k], 0.0)), 0.0, 1.0)
	return out


static func normalize_size(meters: float) -> float:
	if meters <= SIZE_MIN:
		return 0.0
	return clampf(log(meters / SIZE_MIN) / log(SIZE_MAX / SIZE_MIN), 0.0, 1.0)


## Taille en mètres correspondant à une valeur normalisée (pour les descriptions).
static func denormalize_size(v: float) -> float:
	return SIZE_MIN * pow(SIZE_MAX / SIZE_MIN, clampf(v, 0.0, 1.0))


static func verb_index(verb: String) -> int:
	return VERBS.find(verb)


## Vecteur one-hot (13) dans l'ordre de WorldRules.VERBS ; verbe inconnu -> zéros.
static func verb_onehot(verb: String) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(VERB_DIM)
	out.fill(0.0)
	var i := verb_index(verb)
	if i >= 0:
		out[i] = 1.0
	return out


## Contexte (5) : d = {holding, container_full, in_water, near_water, night}.
## Valeurs booléennes, réelles (0..1) ou texte (non vide = vrai, ex. clé de l'objet tenu).
static func context(d: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(CONTEXT_DIM)
	for k in CONTEXT_DIM:
		out[k] = _truthy(d.get(CONTEXT_KEYS[k]))
	return out


## Entrée complète (32) du modèle d'effets.
static func input(look: Dictionary, verb: String, ctx: Dictionary = {}) -> PackedFloat32Array:
	return compose(appearance(look), verb, context(ctx))


## Assemble une apparence déjà encodée (14), un verbe et un contexte encodé (5).
static func compose(app: PackedFloat32Array, verb: String, ctx: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(INPUT_DIM)
	out.fill(0.0)
	for i in mini(app.size(), APPEARANCE_DIM):
		out[i] = app[i]
	var v := verb_index(verb)
	if v >= 0:
		out[VERB_OFFSET + v] = 1.0
	for i in mini(ctx.size(), CONTEXT_DIM):
		out[CONTEXT_OFFSET + i] = ctx[i]
	return out


## Verbe codé dans une entrée (32) ; "" si aucun.
static func verb_of(x: PackedFloat32Array) -> String:
	var best := -1
	var best_v := 0.5
	for i in VERB_DIM:
		var k := VERB_OFFSET + i
		if k < x.size() and x[k] > best_v:
			best_v = x[k]
			best = i
	return VERBS[best] if best >= 0 else ""


## Partie apparence (14) d'une entrée (32).
static func appearance_of(x: PackedFloat32Array) -> PackedFloat32Array:
	return x.slice(0, APPEARANCE_DIM)


static func _color(v: Variant) -> Color:
	if v is Color:
		return v
	if v is Array or v is PackedFloat32Array or v is PackedFloat64Array:
		if v.size() >= 3:
			return Color(float(v[0]), float(v[1]), float(v[2]))
	if v is String and Color.html_is_valid(v):
		return Color.html(v)
	return Color(0, 0, 0)


static func _truthy(v: Variant) -> float:
	if v == null:
		return 0.0
	if v is bool:
		return 1.0 if v else 0.0
	if v is int or v is float:
		return clampf(float(v), 0.0, 1.0)
	if v is String or v is StringName:
		return 1.0 if str(v) != "" else 0.0
	if v is Object:
		return 1.0 if is_instance_valid(v) else 0.0
	return 1.0


# --- Sérialisation ----------------------------------------------------------------------------
# L'encodeur est sans état : to_dict() décrit l'encodage ; from_dict() vérifie qu'un encodage
# sauvegardé (avec un modèle) est identique à l'encodage courant.

static func to_dict() -> Dictionary:
	return {"format": FORMAT, "version": VERSION, "input_dim": INPUT_DIM, "verbs": VERBS.duplicate(),
		"appearance": APPEARANCE_NAMES.duplicate(), "context": CONTEXT_KEYS.duplicate(),
		"size_range": [SIZE_MIN, SIZE_MAX]}


## Vrai si l'encodage décrit par d est compatible avec l'encodage courant.
static func from_dict(d: Dictionary) -> bool:
	if str(d.get("format", "")) != FORMAT or int(d.get("version", 0)) != VERSION:
		return false
	if int(d.get("input_dim", 0)) != INPUT_DIM:
		return false
	return Array(d.get("verbs", [])) == VERBS and Array(d.get("context", [])) == CONTEXT_KEYS \
			and Array(d.get("appearance", [])) == APPEARANCE_NAMES
