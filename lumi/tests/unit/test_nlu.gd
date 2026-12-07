extends LumiTest
## NLU déterministe : intentions, emplacements (noms), sentiment, insensibilité casse/accents.

## [phrase, intention attendue, nom attendu (facultatif)]
const CASES := [
	["Bonjour Lumi !", "greeting"],
	["coucou toi", "greeting"],
	["Salut !", "greeting"],
	["Au revoir, à demain", "farewell"],
	["Bonne nuit Lumi", "farewell"],
	["Comment ça va ?", "how_are_you"],
	["Bonjour, comment vas-tu ?", "how_are_you"],
	["ça va bien, et toi ?", "how_are_you"],
	["Quoi de neuf ?", "whats_up"],
	["Tu fais quoi ?", "whats_up"],
	["C'est une pomme", "teach_name", "pomme"],
	["Regarde, c'est une grenouille !", "teach_name", "grenouille"],
	["Ça s'appelle une marguerite.", "teach_name", "marguerite"],
	["Ceci est un caillou", "teach_name", "caillou"],
	["Ça, c'est une pomme de pin", "teach_name", "pomme de pin"],
	["c'est l'étang", "teach_name", "étang"],
	["Cette fleur s'appelle Rosie", "teach_name", "Rosie"],
	["C'EST UNE PETITE FLEUR", "teach_name", "fleur"],
	["Je m'appelle Éloïse", "owner_name", "Éloïse"],
	["je m'appelle paul et toi ?", "owner_name", "Paul"],
	["Mon prénom est jean-pierre", "owner_name", "Jean-Pierre"],
	["Appelle-moi Max", "owner_name", "Max"],
	["Moi c'est Sam", "owner_name", "Sam"],
	["Viens ici !", "come_here"],
	["Lumi, tu viens ?", "come_here"],
	["Approche-toi", "come_here"],
	["Regarde là-bas !", "look"],
	["Observe bien", "look"],
	["Bravo, bien joué !", "praise"],
	["Tu es très intelligent", "praise"],
	["Non ! Arrête ça", "scold"],
	["Ce n'est pas bien", "scold"],
	["Tu te souviens de la pomme ?", "memory_question"],
	["Qu'as-tu fait hier ?", "memory_question"],
	["Tu te rappelles ce matin ?", "memory_question"],
	["Va dormir", "sleep"],
	["Il est temps de dormir", "sleep"],
	["Fais dodo", "sleep"],
	["On joue ?", "play"],
	["Viens jouer avec moi !", "play"],
	["Je t'aime Lumi", "affection"],
	["Tu es trop mignon", "affection"],
	["Tu m'as manqué", "affection"],
	["Pourquoi le ciel est bleu ?", "question"],
	["Tu as faim ?", "question"],
	["J'ai mangé une pizza", "unknown"],
	["C'est une bonne idée", "unknown"],
	["Comment ça s'appelle ?", "question"],
	["Je vais très bien", "unknown"],
	["Je suis content", "unknown"],
]


func run() -> void:
	var ok := 0
	for c in CASES:
		var r := Nlu.parse(c[0])
		var good: bool = r["intent"] == c[1]
		if c.size() > 2:
			good = good and str(r["slots"].get("name", "")) == c[2] and r["name"] == c[2]
		if good:
			ok += 1
		check(good, "« %s » -> %s %s (obtenu : %s %s)" % [c[0], c[1], c[2] if c.size() > 2 else "",
			r["intent"], r["slots"]])
	check(ok >= 30, "au moins 30 phrases reconnues (%d/%d)" % [ok, CASES.size()])

	# Plusieurs intentions : la principale d'abord, les autres conservées.
	var multi := Nlu.parse("Coucou, je m'appelle Léa !")
	check(multi["intent"] == "owner_name" and "greeting" in multi["intents"], "salutation + prénom")
	var teach := Nlu.parse("Regarde, c'est une grenouille !")
	check("look" in teach["intents"] and teach["slots"]["article"] == "une", "regarde + article conservé")

	# Insensible à la casse et aux accents.
	var a := Nlu.parse("ÇA S'APPELLE UNE MARGUERITE")
	var b := Nlu.parse("ca s appelle une marguerite")
	check(a["intent"] == b["intent"] and a["intent"] == "teach_name", "casse et accents ignorés")
	check(Nlu.parse("Tu te souviens d'hier ?")["is_question"], "question détectée")

	# Sentiment.
	check(Nlu.parse("Je t'adore, tu es génial !")["sentiment"] > 0.5, "sentiment très positif")
	check(Nlu.parse("Tu es méchant et idiot")["sentiment"] < -0.5, "sentiment très négatif")
	check(Nlu.parse("Ce n'est pas bien")["sentiment"] < 0.0, "négation : « pas bien » négatif")
	check(Nlu.parse("Pas mal du tout")["sentiment"] > 0.0, "« pas mal » positif")
	check(absf(Nlu.parse("La pomme est sur la table")["sentiment"]) < 0.1, "phrase neutre")
	check(Nlu.parse("Je suis triste")["sentiment"] < -0.3, "tristesse négative")

	# Mots-clés pour la recherche de souvenirs.
	var kw: Array = Nlu.parse("Tu te souviens de la grenouille près de l'étang ?")["keywords"]
	check("grenouille" in kw and "etang" in kw, "mots-clés : %s" % [kw])
	# Robustesse : entrées vides ou étranges.
	check(Nlu.parse("")["intent"] == "unknown", "texte vide")
	check(Nlu.parse("??!!…")["intent"] == "question", "ponctuation seule")
	check(Nlu.parse("🙂🙂🙂")["intent"] == "unknown", "emoji seuls")
