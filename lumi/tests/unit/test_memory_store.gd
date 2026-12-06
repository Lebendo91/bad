extends LumiTest
## MemoryStore : création du schéma, CRUD de chaque table, JSON exact (types compris),
## instantanés, file d'écritures (flush, tick, fusion, isolement des rejets), persistance entre
## deux instances successives, performances (2000 expériences en une transaction < 1 s,
## experiences_for < 20 ms). Bases jetables sous user://lumi/test/, supprimées à la fin.

const TABLES := ["episodes", "experiences", "concepts", "instances", "places", "skills", "skill_attempts",
	"social", "messages", "journal", "metrics", "snapshots", "meta"]
var dir := ""


func run() -> void:
	dir = "user://lumi/test/memory_store_%d" % OS.get_process_id()
	_rm_rf(dir)
	var store := MemoryStore.new()
	check(store.open(dir + "/lumi.db"), "ouverture et migration")
	_test_schema(store)
	_test_json()
	_test_crud(store)
	_test_queue(store)
	store.close()
	_test_persistence()
	_test_performance()
	_rm_rf(dir)
	check(not DirAccess.dir_exists_absolute(dir), "bases de test supprimées")
	check(checks >= 86, "toutes les vérifications ont été exécutées (%d)" % checks)


func _test_schema(store: MemoryStore) -> void:
	var names := {}
	for r in store.db.query("SELECT name, type FROM sqlite_master;"):
		names[r["name"]] = r["type"]
	var missing := TABLES.filter(func(t): return names.get(t, "") != "table")
	check(missing.is_empty(), "les %d tables existent %s" % [TABLES.size(), str(missing)])
	for idx in ["idx_experiences_verb_t", "idx_experiences_concept_t", "idx_experiences_t", "idx_episodes_t", "idx_concepts_name",
			"idx_journal_day_t", "idx_metrics_name_t", "idx_messages_t", "idx_skill_attempts_skill_t"]:
		check(names.get(idx, "") == "index", "index %s" % idx)
	check(store.db.schema_version() == MemoryStore.MIGRATIONS.size(), "schema_version = %d" % store.db.schema_version())
	var plan := store.db.query("EXPLAIN QUERY PLAN SELECT id FROM experiences WHERE verb = ? ORDER BY t DESC LIMIT 50;", ["pousser"])
	check(str(plan).contains("idx_experiences_verb_t"), "experiences_for par verbe utilise l'index (verb, t)")


func _test_json() -> void:
	var data := {
		"entier": 3, "negatif": -42, "grand": 9007199254740993, "flottant": 2.5, "flottant_entier": 3.0,
		"temps": 1765000000.123456, "tiers": 1.0 / 3.0, "zero": 0.0, "minuscule": 1.2345678e-7, "enorme": 1.5e300,
		"texte": "galet « rond » \"guillemets\" \\ é\nligne 2", "vide": "", "vrai": true, "nul": null,
		"pos": Vector3(0.1, -2.5, 1234.5677), "p2": Vector2(0.3, 0.7), "cellule": Vector2i(3, -4),
		"couleur": Color(0.1, 0.25, 0.3333, 1.0), "rot": Quaternion(0.0, 0.7071068, 0.0, 0.7071068),
		"xf": Transform3D(Basis.from_euler(Vector3(0.1, 0.2, 0.3)), Vector3(1, 2, 3)), "boite": AABB(Vector3(-1, 0, 2), Vector3(1, 2, 3)),
		"poids": PackedFloat32Array([0.1, -0.2, 1.0 / 3.0, 3.4e38, 1.0e-30]), "f64": PackedFloat64Array([0.1, 1e-300]),
		"ids": PackedInt32Array([1, -2, 3]), "noms": PackedStringArray(["a", "b"]), "octets": PackedByteArray([0, 255, 7]),
		"chemin": PackedVector3Array([Vector3(1, 2, 3), Vector3(0.5, 0, -1)]),
		"par_id": {12: "pomme", 7: [1, 2.0]}, "piege": {"@Vector3": "pas un vecteur"},
		"liste": [1, 2.0, "trois", [4, {"cinq": 5}], null, false], "vide_liste": [], "vide_dict": {},
	}
	var text := MemoryStore.to_json(data)
	check(JSON.parse_string(text) is Dictionary, "to_json produit du JSON standard (%d caractères)" % text.length())
	check(text.contains("\"pos\":{\"@Vector3\":[0.1,-2.5,1234.5677]}"), "Vector3 compact et exact : %s" % text.substr(text.find("\"pos\""), 40))
	check(text.contains("1765000000.123456"), "flottant en pleine précision")
	var back: Variant = MemoryStore.from_json(text)
	check(var_to_str(back) == var_to_str(data), "aller-retour JSON exact, types compris (entiers, flottants, vecteurs, tableaux, clés entières)")
	if var_to_str(back) != var_to_str(data):
		for k in data:
			if var_to_str(back.get(k)) != var_to_str(data[k]):
				printerr("  différence sur %s : %s != %s" % [k, var_to_str(back.get(k)), var_to_str(data[k])])
	check(typeof(back["entier"]) == TYPE_INT and typeof(back["flottant_entier"]) == TYPE_FLOAT, "3 reste un entier, 3.0 reste un flottant")
	check(MemoryStore.from_json(MemoryStore.to_json(&"nom")) == "nom", "StringName relu en String")
	check(MemoryStore.to_json({"x": NAN, "y": INF}) == "{\"x\":null,\"y\":null}", "NaN et infini deviennent null")
	check(MemoryStore.from_json("{pas du json", "défaut") == "défaut", "JSON illisible : valeur par défaut")
	check(MemoryStore.from_json("{\"a\": 1, \"b\": [2, 3.5]}") == {"a": 1, "b": [2, 3.5]}, "JSON étranger relu avec ses entiers")


func _test_crud(store: MemoryStore) -> void:
	var t0 := 2000000.0
	# Épisodes
	var e1 := store.add_episode({"t_start": t0, "t_end": t0 + 30.0, "place": "l'étang", "kind": "decouverte",
		"summary": "Le galet a coulé au fond de l'eau", "valence": 0.6, "arousal": 0.4, "importance": 0.8, "entities": ["galet_3", "étang"]})
	var e2 := store.add_episode({"t_start": t0 + 100.0, "summary": "La balle roule", "valence": 3.0, "simulated": true})
	check(e1 > 0 and e2 > e1, "épisodes créés")
	var rec := store.recent_episodes(5)
	check(rec.size() == 2 and rec[0]["id"] == e2 and rec[1]["entities"] == ["galet_3", "étang"], "recent_episodes : du plus récent, entités décodées")
	check(rec[0]["valence"] == 1.0 and rec[0]["simulated"] == true and rec[0]["t_end"] == t0 + 100.0, "valence bornée, t_end par défaut, simulé")
	check(store.episodes_with("galet_3").size() == 1 and store.episodes_with("étang").size() == 1 and store.episodes_with("ROULE").size() == 1, "episodes_with (clé, lieu accentué, casse)")
	check(store.episodes_with("100%").is_empty() and store.episodes_with("a_b").is_empty(), "episodes_with échappe % et _ (« a_b » ne capture pas « La balle »)")
	check(store.update_episode(e1, {"importance": 0.2, "summary": "Le galet a coulé"}) and store.recent_episodes(5)[1]["importance"] == 0.2, "update_episode")
	check(store.episodes_between(t0, t0 + 50.0).size() == 1, "episodes_between")
	check(store.delete_episodes([e2]) == 1 and store.recent_episodes(5).size() == 1, "delete_episodes")
	# Expériences
	store.add_experience({"t": t0, "verb": "pousser", "instance_key": "balle_1", "concept_id": 4, "appearance": PackedFloat32Array([0.9, 0.1]),
		"context": {"outil": "", "pos": Vector3(1, 0, 2)}, "effects": [0.8, 0.0], "predicted": [0.5, 0.1], "surprise": 0.3, "reward": 0.1})
	store.add_experience({"t": t0 + 1.0, "verb": "toucher"})
	store.add_experience({"verb": ""})
	var ex := store.experiences_for("pousser")
	check(ex.size() == 1 and ex[0]["concept_id"] == 4 and ex[0]["appearance"] == PackedFloat32Array([0.9, 0.1]), "add_experience / experiences_for(verbe)")
	check(ex[0]["context"]["pos"] == Vector3(1, 0, 2) and ex[0]["effects"] == [0.8, 0.0] and is_equal_approx(ex[0]["surprise"], 0.3), "colonnes JSON et réels relus")
	check(store.experiences_for("", 4).size() == 1 and store.experiences_for().size() == 2, "experiences_for(concept) et sans filtre (verbe vide ignoré)")
	check(store.experiences_for("toucher")[0]["concept_id"] == -1, "concept inconnu = −1")
	check(store.prune_experiences(1) == 1 and store.experiences_for().size() == 1 and store.experiences_for()[0]["verb"] == "toucher", "prune_experiences garde les plus récentes")
	# Concepts
	var c1 := store.upsert_concept({"prototype": {"teinte": 0.1, "taille": 0.3}, "count": 1, "valence": 0.2, "first_seen": t0})
	check(c1 > 0 and store.concept(c1)["name"] == "" and store.concept(c1)["last_seen"] == t0, "upsert_concept crée (sans nom)")
	check(store.upsert_concept({"id": c1, "count": 5, "last_seen": t0 + 9.0}) == c1, "upsert_concept met à jour")
	var c := store.concept(c1)
	check(c["count"] == 5 and c["first_seen"] == t0 and c["prototype"] == {"teinte": 0.1, "taille": 0.3}, "mise à jour partielle : les autres champs sont gardés")
	check(store.set_concept_name(c1, "Écureuil") and store.concept_by_name("écureuil")["id"] == c1, "set_concept_name / concept_by_name (casse, accents)")
	check(store.upsert_concept({"id": 99, "name": "pomme", "first_seen": t0}) == 99 and store.concept_by_name("pomme")["id"] == 99, "upsert avec id imposé")
	check(store.concepts().size() == 2 and store.concept_by_name("inconnu").is_empty() and not store.set_concept_name(12345, "x"), "concepts() ; nom inconnu")
	check(store.db.exec("DELETE FROM concepts WHERE id = ?;", [99]) and store.concepts().size() == 1, "suppression d'un concept")
	# Instances
	store.upsert_instance({"key": "pomme_2", "concept_id": c1, "last_pos": Vector3(3.5, 0.2, -7.25), "last_seen": t0, "times_seen": 1})
	store.upsert_instance({"key": "pomme_2", "times_seen": 2, "notes": {"mangeable": true}})
	check(store.pending_writes() == 1, "mises à jour d'une même instance fusionnées dans la file")
	var inst := store.instance("pomme_2")
	check(inst["last_pos"] == Vector3(3.5, 0.2, -7.25) and inst["times_seen"] == 2 and inst["notes"] == {"mangeable": true} and inst["concept_id"] == c1, "instance relue (Vector3, fusion)")
	check(store.instance("inconnue").is_empty() and store.forget_instance("pomme_2") and store.instance("pomme_2").is_empty(), "forget_instance")
	# Lieux
	var p1 := store.add_place({"name": "le nid", "pos": Vector3(1, 0, -2), "kind": "abri"})
	store.visit_place(p1, t0 + 5.0)
	store.visit_place(p1, t0 + 6.0, 0.7)
	var pl := store.places()
	check(pl.size() == 1 and pl[0]["visits"] == 2 and pl[0]["last_visit"] == t0 + 6.0 and is_equal_approx(pl[0]["valence"], 0.7) and pl[0]["x"] == 1.0 and pl[0]["z"] == -2.0, "lieux : ajout, visites, valence")
	check(store.set_place_name(p1, "la maison") and store.places()[0]["name"] == "la maison", "set_place_name")
	# Compétences
	store.update_skill("sauter_sur", {"mu": [0.5, 0.6], "sigma": 0.2})
	store.add_skill_attempt("sauter_sur", {"hauteur": 0.4}, {"power": 0.5, "lift": 0.6}, {"landed_on": "pierre_1"}, true, t0)
	store.add_skill_attempt("sauter_sur", {"hauteur": 0.6}, {"power": 0.4, "lift": 0.5}, {"landed_on": "ground"}, false, t0 + 1.0)
	store.add_skill_attempt("nager", {}, {}, {}, true, t0 + 2.0)
	var st := store.skill_stats("sauter_sur")
	check(st["attempts"] == 2 and st["successes"] == 1 and is_equal_approx(st["success_rate"], 0.5) and st["params"]["sigma"] == 0.2, "skill_stats : compteurs tenus par les essais")
	var att := store.skill_attempts("sauter_sur", 10)
	check(att.size() == 2 and att[0]["success"] == true and att[1]["outcome"]["landed_on"] == "ground", "skill_attempts chronologiques")
	check(store.skill_stats("nager")["attempts"] == 1 and store.skill_stats("inconnue").is_empty(), "compétence créée par son premier essai")
	store.update_skill("sauter_sur", {"sigma": 0.1}, 10, 12)
	check(store.skill_stats("sauter_sur")["successes"] == 10, "compteurs absolus bornés (réussites ≤ essais)")
	check(store.db.exec("DELETE FROM skills WHERE name = 'sauter_sur';") and store.skill_attempts("sauter_sur").is_empty(), "suppression en cascade des essais (clé étrangère)")
	check(not store.db.exec("INSERT INTO skill_attempts (t, skill) VALUES (0, 'fantome');"), "clé étrangère : essai d'une compétence inexistante refusé")
	# Social
	check(store.social_set("prenom", "Camille") and store.social_get("prenom") == "Camille", "social_set / social_get")
	check(store.social_set("prefs", {"couleur": "bleu", "age": 34}) and store.social_get("prefs")["age"] == 34, "valeur sociale structurée")
	check(store.social_set("prenom", "Cam") and store.social_get("prenom") == "Cam" and store.social_all().size() == 2, "mise à jour sociale")
	check(store.social_set("prenom", null) and store.social_get("prenom", "?") == "?", "effacement d'un fait social")
	# Messages
	var m1 := store.add_message("owner", "Bonjour Lumi !", {"type": "salutation"})
	var m2 := store.add_message("lumi", "Bonjour !")
	check(m1 > 0 and m2 > m1 and store.add_message("robot", "x") == -1 and store.add_message("owner", "  ") == -1, "add_message (rôles et texte vides refusés)")
	var msgs := store.recent_messages(5)
	check(msgs.size() == 2 and msgs[0]["role"] == "owner" and msgs[0]["intent"] == {"type": "salutation"} and msgs[1]["text"] == "Bonjour !", "recent_messages dans l'ordre de la conversation")
	check(not store.db.exec("INSERT INTO messages (t, role, text) VALUES (0, 'autre', 'x');"), "contrainte de rôle portée par la base")
	# Journal
	var day := MemoryStore.day_of(t0)
	store.add_journal("J'ai vu une grenouille.", "decouverte", false, t0 + 10.0)
	store.add_journal("Pendant ton absence, j'ai dormi.", "repos", true, t0 + 5.0)
	store.add_journal("Hier soir.", "moment", false, t0 - 86400.0)
	var jd := store.journal_for_day(day)
	check(jd.size() == 2 and jd[0]["simulated"] == true and jd[1]["text"] == "J'ai vu une grenouille." and jd[0]["day"] == day, "journal_for_day chronologique, simulé marqué")
	var days := store.journal_days(5)
	check(days.size() == 2 and days[0]["day"] == day and days[0]["entries"] == 2 and days[0]["simulated_entries"] == 1, "journal_days")
	# Métriques
	for i in 5:
		store.add_metric("erreur_prediction", 1.0 / (i + 1), t0 + i)
	store.add_metric("erreur_prediction", NAN)
	var series := store.metric_series("erreur_prediction", 3)
	check(series.size() == 3 and series[0]["t"] == t0 + 2.0 and is_equal_approx(series[2]["value"], 0.2), "metric_series : derniers points, chronologiques, NaN ignoré")
	# Instantanés et méta
	var snap := {"intentions": [{"type": "explorer", "cible": Vector3(4, 0, 5)}], "humeur": {"joie": 0.75}, "jours": 3, "poids": PackedFloat32Array([0.25, -1.5])}
	check(store.save_snapshot("esprit", snap) and var_to_str(store.load_snapshot("esprit")) == var_to_str(snap), "instantané : aller-retour exact")
	check(store.save_snapshot("esprit", {"v": 2}) and store.load_snapshot("esprit") == {"v": 2} and store.load_snapshot("absent") == {}, "instantané remplacé ; absent = {}")
	check(store.meta_set("derniere_session", {"t": t0, "n": 4}) and store.meta_get("derniere_session")["n"] == 4 and store.meta_get("absente", 7) == 7, "meta_set / meta_get")
	check(not store.meta_set("schema_version", 99) and store.db.schema_version() == MemoryStore.MIGRATIONS.size(), "schema_version protégé")


func _test_queue(store: MemoryStore) -> void:
	var before := int(store.db.query("SELECT COUNT(*) AS n FROM metrics;")[0]["n"])
	for i in 10:
		store.add_metric("file", float(i), 3000000.0 + i)
	check(store.pending_writes() == 10, "écritures fréquentes mises en file")
	check(int(store.db.query("SELECT COUNT(*) AS n FROM metrics;")[0]["n"]) == before, "rien n'est écrit avant le vidage")
	store.tick(1.0)
	check(store.pending_writes() == 10, "tick(1 s) : pas encore de vidage")
	store.tick(4.5)
	check(store.pending_writes() == 0 and int(store.db.query("SELECT COUNT(*) AS n FROM metrics;")[0]["n"]) == before + 10, "tick : vidage toutes les 5 s, en une transaction")
	check(not store.db.in_transaction() and store.last_flush_ms >= 0.0, "transaction refermée après le vidage (%.2f ms)" % store.last_flush_ms)
	store.add_metric("file", 1.0, 3000100.0)
	store._enqueue("INSERT INTO metrics (t, name, value) VALUES (?, ?, ?);", [0.0, "", 1.0])  # viole CHECK (name <> '')
	store.add_metric("file", 2.0, 3000101.0)
	var rejected := store.rejected_writes
	check(not store.flush() and store.rejected_writes == rejected + 1, "écriture invalide rejetée et comptée")
	check(int(store.db.query("SELECT COUNT(*) AS n FROM metrics;")[0]["n"]) == before + 12 and store.pending_writes() == 0, "les autres écritures de la même transaction sont gardées")


func _test_persistence() -> void:
	var p := dir + "/persistance.db"
	var a := MemoryStore.new()
	a.open(p)
	var cid := a.upsert_concept({"name": "galet", "prototype": {"rondeur": 0.8}, "count": 3, "first_seen": 10.0})
	a.add_experience({"t": 11.0, "verb": "lancer", "concept_id": cid, "effects": [0.0, 0.9]})
	a.upsert_instance({"key": "galet_1", "concept_id": cid, "last_pos": Vector3(2, 0, 3)})
	a.social_set("prenom", "Camille")
	a.save_snapshot("esprit", {"pile": ["explorer", "jouer"], "jour": 2})
	a.add_journal("J'ai appris que les galets coulent.", "apprentissage", false, 12.0)
	a.close()
	var b := MemoryStore.new()
	check(b.open(p) and b.db.last_recovery == "", "seconde instance : réouverture normale")
	check(b.concept_by_name("galet")["prototype"] == {"rondeur": 0.8} and b.experiences_for("lancer", cid).size() == 1, "concept et expérience retrouvés")
	check(b.instance("galet_1")["last_pos"] == Vector3(2, 0, 3) and b.social_get("prenom") == "Camille", "instance et mémoire sociale retrouvées")
	check(b.load_snapshot("esprit") == {"pile": ["explorer", "jouer"], "jour": 2} and b.journal_for_day(0).size() == 1, "instantané et journal retrouvés")
	b.add_metric("oubli", 1.0, 20.0)  # en file, sans close() : vidé à la libération de l'objet
	b = null
	var c := MemoryStore.new()
	check(c.open(p) and c.metric_series("oubli").size() == 1, "file vidée même sans close() (libération de l'objet)")
	c.close()


func _test_performance() -> void:
	var store := MemoryStore.new()
	store.open(dir + "/perf.db")
	var t0 := Time.get_ticks_usec()
	for i in 2000:
		var app := PackedFloat32Array()
		app.resize(14)
		for j in 14:
			app[j] = fmod(i * 0.37 + j * 0.11, 1.0)
		store.add_experience({"t": 4000000.0 + i, "verb": ["pousser", "toucher", "lancer", "secouer"][i % 4], "instance_key": "obj_%d" % (i % 40),
			"concept_id": i % 25, "appearance": app, "context": {"outil": -1, "heure": 14.5, "proche_eau": i % 2 == 0},
			"effects": [0.1, 0.0, 0.0, 0.2, 0.0, 0.0, 0.5, 0.0, 0.0, 1.0], "predicted": [0.12, 0.01, 0.0, 0.18, 0.0, 0.0, 0.45, 0.0, 0.02, 0.9],
			"surprise": 0.05, "reward": 0.2})
	var t_queue := (Time.get_ticks_usec() - t0) / 1000.0
	check(store.flush(), "2000 expériences écrites")
	var t_total := (Time.get_ticks_usec() - t0) / 1000.0
	check(t_total < 1000.0, "2000 expériences encodées et insérées en une transaction en %.0f ms (< 1000 ; file %.0f ms, transaction %.0f ms)" % [t_total, t_queue, store.last_flush_ms])
	check(int(store.db.query("SELECT COUNT(*) AS n FROM experiences;")[0]["n"]) == 2000, "2000 lignes présentes")
	for q in [["pousser", -1], ["", 7], ["lancer", 2]]:
		var t1 := Time.get_ticks_usec()
		var rows := store.experiences_for(q[0], q[1], 50)
		var ms := (Time.get_ticks_usec() - t1) / 1000.0
		check(rows.size() > 0 and ms < 20.0, "experiences_for(%s, %d, 50) : %d lignes en %.2f ms (< 20)" % [q[0], q[1], rows.size(), ms])
	store.close()


func _rm_rf(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for d in DirAccess.get_directories_at(path):
		_rm_rf(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)
