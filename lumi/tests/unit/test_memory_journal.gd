extends LumiTest
## Journal de LUMI : anti-répétition (« J'ai encore joué avec la balle (3 fois) »), limite d'une
## ligne par minute et par type, moments retenus puis écrits, changement de jour, journées
## simulées, résumé du jour fidèle aux données (rien d'inventé). Base jetable sous
## user://lumi/test/, supprimée à la fin.

var dir := ""
var store: MemoryStore
var journal: Journal
var base_day := 0


func run() -> void:
	dir = "user://lumi/test/memory_journal_%d" % OS.get_process_id()
	_rm_rf(dir)
	store = MemoryStore.new()
	check(store.open(dir + "/lumi.db"), "ouverture de la base de test")
	journal = Journal.new(store)
	# Jours de test loin du jour courant du monde (réservé au résumé, qui lit les messages datés
	# par l'horloge du monde).
	base_day = MemoryStore.day_of(MemoryStore.world_now()) + 10
	_test_repetitions()
	_test_third_person_and_day_change()
	_test_rate_limit()
	_test_simulated()
	_test_day_summary()
	store.close()
	journal = null
	store = null
	_rm_rf(dir)
	check(not DirAccess.dir_exists_absolute(dir), "base de test supprimée")
	check(checks >= 46, "toutes les vérifications ont été exécutées (%d)" % checks)


func _t(day: int, seconds: float) -> float:
	return day * MemoryStore.DAY + seconds


func _texts(day: int, kind := "") -> PackedStringArray:
	var out := PackedStringArray()
	for l in store.journal_for_day(day):
		if kind.is_empty() or l["kind"] == kind:
			out.append(l["text"])
	return out


func _test_repetitions() -> void:
	var d := base_day
	var t := _t(d, 3600.0)
	check(journal.note_moment("jeu", "j'ai joué avec la balle", 0.5, t), "première fois : ligne écrite tout de suite")
	check(not journal.note_moment("jeu", "J'ai joué avec la balle.", 0.5, t + 10.0), "répétition à +10 s : fusionnée")
	check(not journal.note_moment("play", "J'ai joué avec la balle !", 0.5, t + 20.0), "répétition à +20 s (synonyme de type, ponctuation ignorée) : fusionnée")
	check(_texts(d).size() == 1, "une seule ligne pendant la minute")
	check(journal.note_moment("jeu", "J'ai joué avec la balle", 0.5, t + 70.0), "après une minute : ligne de synthèse")
	var lines := _texts(d)
	check(lines == PackedStringArray(["J'ai joué avec la balle.", "J'ai encore joué avec la balle (3 fois)."]), "fusion : %s" % " | ".join(lines))
	var rows := store.journal_for_day(d)
	check(is_equal_approx(float(rows[1]["t"]), t + 70.0) and rows[1]["kind"] == Journal.KIND_PLAY, "synthèse datée du dernier moment, type canonique")
	check(not journal.note_moment("jeu", "J'ai joué avec la balle", 0.5, t + 80.0), "nouvelle répétition dans la minute : retenue")
	check(journal.flush() == 1, "flush() écrit la répétition en attente")
	lines = _texts(d)
	check(lines.size() == 3 and lines[2] == "J'ai encore joué avec la balle.", "une seule répétition : « encore » sans compteur (%s)" % lines[-1])
	check(journal.flush() == 0, "flush() sans rien en attente : aucune ligne")


func _test_third_person_and_day_change() -> void:
	var d := base_day + 1
	var t := _t(d, MemoryStore.DAY - 30.0)  # 30 s avant minuit
	check(journal.note_moment("jeu", "Lumi a joué avec la balle", 0.5, t), "troisième personne : première ligne")
	journal.note_moment("jeu", "Lumi a joué avec la balle", 0.5, t + 5.0)
	journal.note_moment("jeu", "Lumi a joué avec la balle", 0.5, t + 6.0)
	check(_texts(d).size() == 1, "répétitions retenues")
	# Le moment suivant tombe le lendemain : les répétitions de la veille sont écrites la veille.
	check(journal.note_moment("jeu", "Lumi a joué avec la balle", 0.5, t + 40.0), "nouveau jour : la phrase repart de zéro")
	var lines := _texts(d)
	check(lines.size() == 2 and lines[1] == "Lumi a encore joué avec la balle (2 fois).", "changement de jour : « %s »" % lines[-1])
	check(_texts(d + 1) == PackedStringArray(["Lumi a joué avec la balle."]), "le lendemain commence par la phrase simple")
	check(Journal._encore("Balle lancée", 3) == "Balle lancée (encore 3 fois).", "sans auxiliaire : « (encore 3 fois) »")
	check(Journal._encore("Je suis allé à la fenêtre.", 2) == "Je suis encore allé à la fenêtre (2 fois).", "auxiliaire « être »")


func _test_rate_limit() -> void:
	var d := base_day + 2
	var t := _t(d, 7200.0)
	check(journal.note_moment("decouverte", "J'ai découvert que les galets coulent", 0.6, t), "découverte écrite")
	check(not journal.note_moment("discovery", "J'ai découvert la pluie", 0.4, t + 30.0), "autre découverte dans la minute : retenue")
	check(not journal.note_moment("decouverte", "J'ai découvert le miroir", 0.9, t + 40.0), "découverte plus importante dans la minute : la remplace")
	check(journal.note_moment("emotion", "Je suis content", 0.5, t + 45.0), "autre type : limite indépendante")
	check(_texts(d, Journal.KIND_DISCOVERY).size() == 1, "au plus une ligne par minute et par type")
	# Moment suivant (répétition d'émotion, fusionnée) : la minute des découvertes est écoulée.
	check(not journal.note_moment("emotion", "je suis content !", 0.5, t + 65.0), "répétition d'émotion fusionnée")
	var disc := _texts(d, Journal.KIND_DISCOVERY)
	check(disc == PackedStringArray(["J'ai découvert que les galets coulent.", "J'ai découvert le miroir."]),
		"moment retenu écrit une fois la minute écoulée, le moins important abandonné (%s)" % " | ".join(disc))
	var miroir := store.journal_for_day(d).filter(func(r: Dictionary) -> bool: return str(r["text"]).contains("miroir"))
	check(miroir.size() == 1 and is_equal_approx(float(miroir[0]["t"]), t + 40.0), "ligne retenue datée de son moment")
	journal.note_moment("decouverte", "J'ai découvert une plume", 0.5, t + 80.0)
	journal.note_moment("decouverte", "j'ai découvert une plume", 0.5, t + 90.0)
	check(journal.flush() == 2, "flush() : moment retenu et répétition en attente écrits")
	check(_texts(d, Journal.KIND_DISCOVERY)[-1] == "J'ai découvert une plume (2 fois).", "moment retenu répété : compteur")
	check(_texts(d, Journal.KIND_EMOTION) == PackedStringArray(["Je suis content.", "Je suis encore content."]), "répétition d'émotion écrite au vidage")


func _test_simulated() -> void:
	var d := base_day + 3
	journal.offline = true
	check(journal.note_moment("repos", "J'ai fait une sieste au soleil", 0.3, _t(d, 1000.0)), "hors ligne : ligne écrite")
	journal.offline = false
	journal.note_moment("repas", "J'ai mangé une baie", 0.3, _t(d, 2000.0), true)
	var rows := store.journal_for_day(d)
	check(rows.size() == 2 and rows[0]["simulated"] and rows[1]["simulated"], "entrées marquées simulées")
	var s := journal.compose_day_summary(d)
	check(s == "Pendant ton absence (journée simulée) : Aujourd'hui, j'ai fait une sieste au soleil. J'ai mangé une baie.", "résumé d'une journée simulée : %s" % s)
	check(not s.contains("découvert") and not s.contains("avec toi"), "rien d'inventé (ni découverte ni temps avec toi)")
	journal.note_moment("emotion", "J'étais calme", 0.4, _t(d, 3000.0))
	s = journal.compose_day_summary(d)
	check(s == "Aujourd'hui, j'ai fait une sieste au soleil. J'ai mangé une baie. J'étais calme. Une partie de cette journée a été simulée pendant ton absence.",
		"journée en partie simulée : %s" % s)


func _test_day_summary() -> void:
	store.add_message("owner", "Bonjour Lumi !")
	store.add_message("lumi", "Bonjour !")
	var d := MemoryStore.day_of(float(store.recent_messages(1)[0]["t"]))
	var t0 := d * MemoryStore.DAY
	check(journal.compose_day_summary(d) == "Aujourd'hui, tu m'as écrit 1 fois.", "résumé avec un seul message : %s" % journal.compose_day_summary(d))
	store.add_episode({"t_start": t0 + 3600.0, "t_end": t0 + 4200.0, "kind": "proprietaire", "summary": "Camille m'a lancé la balle",
		"valence": 0.7, "arousal": 0.5, "importance": 0.8})
	store.add_episode({"t_start": t0 + 9000.0, "t_end": t0 + 9300.0, "kind": "owner", "summary": "Camille m'a parlé"})
	store.add_episode({"t_start": t0 + 5000.0, "t_end": t0 + 5100.0, "kind": "decouverte", "summary": "les galets coulent"})
	journal.note_moment("emotion", "J'étais content de te voir", 0.6, t0 + 3700.0)
	journal.note_moment("jeu", "J'ai joué avec la balle", 0.5, t0 + 3800.0)
	journal.note_moment("decouverte", "J'ai découvert que les galets coulent", 0.8, t0 + 5000.0)
	journal.note_moment("decouverte", "J'ai découvert que la balle rebondit", 0.7, t0 + 5200.0)
	journal.note_moment("apprentissage", "J'ai appris à pousser la balle vers toi", 0.7, t0 + 6000.0)
	var expected := " ".join(PackedStringArray([
		"Aujourd'hui, j'ai découvert que les galets coulent.",
		"Puis j'ai découvert que la balle rebondit.",
		"J'ai appris à pousser la balle vers toi.",
		"J'ai joué avec la balle.",
		"J'étais content de te voir.",
		"J'ai passé environ 15 minutes avec toi, et tu m'as écrit 1 fois.",
	]))
	var s := journal.compose_day_summary(d)
	check(s == expected, "résumé fidèle : %s" % s)
	check(journal.write_day_summary(d) == expected, "résumé écrit dans le journal")
	var summaries := store.journal_for_day(d).filter(func(r: Dictionary) -> bool: return r["kind"] == Journal.KIND_SUMMARY)
	check(summaries.size() == 1 and is_equal_approx(float(summaries[0]["t"]), t0 + MemoryStore.DAY - 1.0), "résumé daté de la fin de la journée")
	check(journal.write_day_summary(d) == expected and _texts(d, Journal.KIND_SUMMARY).size() == 1, "résumé écrit une seule fois par jour")
	check(journal.compose_day_summary(d) == expected, "le résumé ne se résume pas lui-même")
	var full := base_day + 6
	var k := 0
	for line in ["J'ai découvert l'eau", "J'ai découvert le sable", "J'ai découvert la lune", "J'ai découvert le vent", "J'ai découvert l'écho"]:
		journal.note_moment("decouverte", line, 0.5, _t(full, 1000.0 + 100.0 * k))
		k += 1
	for line in ["J'ai appris à sauter", "J'ai appris à rouler", "J'ai appris à attendre", "J'ai appris à écouter"]:
		journal.note_moment("apprentissage", line, 0.5, _t(full, 1000.0 + 100.0 * k))
		k += 1
	journal.note_moment("competence", "Je lance la balle plus loin", 0.5, _t(full, 5000.0))
	journal.note_moment("jeu", "J'ai couru après la balle", 0.5, _t(full, 5100.0))
	journal.note_moment("emotion", "J'étais joyeux", 0.5, _t(full, 5200.0))
	journal.note_moment("proprietaire", "Camille m'a fait un câlin", 0.5, _t(full, 5300.0))
	s = journal.compose_day_summary(full)
	check(s.contains("3 autres découvertes") and s.contains("J'étais joyeux.") and s.ends_with("Camille m'a fait un câlin.") and not s.contains("couru"),
		"journée chargée : 7 phrases au plus, humeur et moment avec toi gardés (%s)" % s)
	var calm := base_day + 4
	store.add_episode({"t_start": _t(calm, 100.0), "t_end": _t(calm, 400.0), "kind": "jeu", "summary": "course dans l'herbe",
		"valence": 0.6, "arousal": 0.8, "importance": 0.5})
	check(journal.compose_day_summary(calm) == "Aujourd'hui, c'était une belle journée, pleine d'entrain.", "sans ligne d'émotion : tonalité tirée des épisodes")
	check(journal.compose_day_summary(base_day + 5) == "" and journal.write_day_summary(base_day + 5) == "", "journée vide : aucun résumé")
	check(store.journal_for_day(base_day + 5).is_empty(), "journée vide : rien d'écrit")


func _rm_rf(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for d in DirAccess.get_directories_at(path):
		_rm_rf(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
