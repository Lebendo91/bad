# LUMI — Persistance et vie hors ligne

Code : `src/persistence/persistence.gd` (`Persistence`), `src/persistence/offline_sim.gd`
(`OfflineSim`), assemblage dans `src/main.gd`. Décision : ADR 0006. Tests :
`tests/unit/test_persistence.gd` (dont M7 en deux processus), `tests/unit/test_offline_sim.gd` (M8),
`tests/unit/test_main_boot.gd`.

## Quoi

Une sauvegarde complète écrit, en **une seule transaction** SQLite :

| Instantané (`snapshots`) | Contenu |
|---|---|
| `world` | `World.to_save()` : états des objets, positions des objets mobiles, objets nés pendant la vie, vie ambiante |
| `creature` | position et orientation de Lumi |
| `mind` | `Mind.to_save()` : besoins, émotions, personnalité, social, connaissances, modèles appris (effets, Q, saut, progrès) ; les croyances sont à part (ligne suivante) |
| `mind_beliefs` | croyances de l'esprit (objets vus, lieux, carte apprise, concepts) : écrites seulement lors d'une sauvegarde complète |
| `clock` | `SimClock.to_dict()` (temps du monde, naissance) |

Méta (`meta`) : `last_real_unix` (dernier temps réel), `save_count`, `save_version`,
`last_save_reason`, `last_daily_backup_day`, `last_offline` (bilan de la dernière absence).
Les écritures fréquentes de la mémoire (expériences, journal…) passent par la file de
`MemoryStore`, vidée avant la transaction et toutes les 5 s (`MemoryStore.tick`, chaque image).
Chaque sauvegarde émet `Events.saved(ok, ms)`. Sauvegarde **légère** (automatique, 4 sur 5) : sans les
croyances, ≈ 9,5 ms ; **complète** (fermeture, moment marquant, 1 automatique sur 5) : ≈ 35 ms
(mesures après 10 min de vie, voir `docs/reports/performances.md` §7).

Élagage quotidien, après la copie de secours : expériences brutes au-delà des 20 000 plus récentes
et métriques de plus de 60 jours. Les souvenirs (épisodes, journal, concepts, lieux) sont gardés.

## Quand

- au **premier lancement** (base vide) et au **retour** après une absence simulée ;
- **toutes les 120 s** de jeu ;
- sur un **moment marquant** de l'esprit (signal `Mind.moment`), au plus toutes les 30 s ;
- à la **fermeture** : `auto_accept_quit = false`, sauvegarde complète, fermeture de la base, sortie ;
- **copie de secours quotidienne** (première sauvegarde de chaque jour réel) par `LumiDB.backup`
  (rotation : 5 récentes + 1 par jour sur 7 jours, restauration automatique si la base est corrompue).

## Où

Uniquement sous `user://lumi/` : `lumi.db` (WAL), `backups/`, `logs/`, `settings.cfg`. Les tests
utilisent `user://lumi/test/…` (argument `--db=<chemin>`, refusé hors de `user://lumi/`).

## Au démarrage

Ordre (`main.gd`) : réglages → `MemoryStore.open` → `World.build` puis `from_save` → horloge
restaurée → temps écoulé → `OfflineSim` → créature à sa pose (sinon au nid ; pose invalide ou dans
l'eau profonde → nid) → caméra → `Mind.setup` (recharge l'instantané) puis `from_save` de l'état
après l'absence → dialogue et interface.

**Temps écoulé** = maintenant − `last_real_unix`, borné à [0, `time/offline_cap_hours`] (168 h par
défaut), × `time/time_scale`. Horloge système reculée → 0 (journalisé). L'horloge du monde avance de
tout l'écart réel × échelle (elle reste à l'heure réelle) ; seules les dernières 168 h sont simulées.

## Règles de la vie hors ligne (`OfflineSim`)

- Pas de 10 min de temps du monde ; **déterministe** : graine = `hash(save_count, temps du monde
  sauvegardé)`, mêmes entrées → même résultat et même monde.
- Besoins : taux de `Needs` (réutilisés tels quels). Sommeil toute la nuit (`SimClock.phase_at`),
  réveil le jour si l'énergie ≥ 0,6, sieste si l'énergie < 0,15.
- Repas quand la satiété < 0,45, seulement aux **sources connues** de Lumi : instances de concepts
  dont la nutrition moyenne observée ≥ 0,1 et le goût ≥ −0,1, ou objets déjà goûtés avec profit
  (expériences « eat »). Les bouchées sont **réellement consommées** dans le monde (baies
  décomptées, objet mangé), la repousse suit `World.update_world`.
- Émotions : retour vers leurs lignes de base (`Emotions.update_baselines` + `tick`) ; le besoin
  social baisse, la tristesse de fond monte : le propriétaire manque.
- Sorties : épisodes (`sommeil`, `repas`, `absence`) et lignes de journal **marqués simulés**, résumé
  véridique (« Pendant ton absence (8 h 00, résumé simulé) : … »), affiché discrètement dans la
  discussion si l'absence dépasse 30 min et disponible pour le dialogue.
- **Aucun apprentissage** : seuls les dictionnaires `needs` et `emotions` de l'état de l'esprit sont
  remplacés ; modèles, carte cognitive, croyances et connaissances restent identiques (testé).

## Limites connues

- Lumi ne se déplace pas pendant l'absence : il reprend à sa pose sauvegardée, même s'il a dormi.
- Les objets mobiles, la vie ambiante et l'eau ne sont pas simulés hors ligne (seulement la
  repousse et les repas).
- Une absence de moins de 10 min ne laisse pas d'épisode « absence » (les besoins évoluent quand même).
- Une fermeture brutale (sans demande de fermeture) perd au plus 120 s de jeu, et jusqu'à 10 min
  pour les croyances (objets vus, carte), écrites seulement lors des sauvegardes complètes.
