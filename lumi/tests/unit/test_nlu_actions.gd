extends LumiTest
## Demandes d'action avec cible (aller, s'approcher, sauter, manger) : comprises par les règles,
## sans confusion avec « viens », « va dormir » ou une interdiction.

## [phrase, intention attendue, cible attendue]
const CASES := [
	["va voir l'étang", "go_place", "etang"],
	["Va à l'étang", "go_place", "etang"],
	["va jusqu'à la clairière", "go_place", "clairiere"],
	["approche-toi de la lanterne", "approach", "lanterne"],
	["va près de l'arbre", "approach", "arbre"],
	["saute", "jump", ""],
	["saute sur la souche", "jump", "souche"],
	["mange la pomme", "eat", "pomme"],
	["viens ici", "come_here", ""],
	["approche-toi", "come_here", ""],
	["va dormir", "sleep", ""],
	["va jouer", "play", ""],
	["tu vas bien ?", "how_are_you", ""],
]


func run() -> void:
	var ok := 0
	for c in CASES:
		var r: Dictionary = Nlu.parse(str(c[0]))
		var tg := str((r["slots"] as Dictionary).get("target", ""))
		var good: bool = r["intent"] == c[1] and tg == c[2]
		ok += 1 if good else 0
		check(good, "« %s » -> %s/%s (obtenu : %s/%s)" % [c[0], c[1], c[2], r["intent"], tg])
	check(ok == CASES.size(), "toutes les demandes d'action reconnues (%d/%d)" % [ok, CASES.size()])
	var neg: Dictionary = Nlu.parse("ne mange pas ça")
	check(not neg["intent"] in ["eat", "go_place", "jump"], "une interdiction n'est pas une demande")
	check(LlmNlu.rules_suffice(Nlu.parse("va voir l'étang")), "règles suffisantes pour un lieu nommé")
