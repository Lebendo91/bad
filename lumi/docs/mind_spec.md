# LUMI — Spécification de l'esprit (`src/mind/`)

Complète `architecture.md` §6 et `contracts.md` §5. Rien n'est écrit pour un objet
particulier : l'esprit ne connaît que des **verbes moteurs**, des **apparences**
perçues et des **effets** observés. Tout ce qu'il « sait » du monde vient de
l'expérience (tables `experiences`, `concepts`, `places`…) et des modèles appris
(`src/learning/`).

## 1. Découpage

| Fichier | Classe | Rôle |
|---|---|---|
| perception.gd | `Perception` | vue (champ, portée, occultation, bruit), ouïe, toucher, événements |
| cognitive_map.gd | `CognitiveMap` | carte apprise (sol vu, hauteur, passable, coûts appris), A*, frontières |
| beliefs.gd | `Beliefs` | ce que Lumi croit : instances connues, concepts, lieux, événements récents, focus d'attention |
| needs.gd | `Needs` | énergie, satiété, confort, besoin social, stimulation |
| emotions.gd | `Emotions` | 9 émotions (intensité, cause, demi-vie, ligne de base), humeur valence/éveil |
| personality.gd | `Personality` | traits lents (curiosité, sociabilité, espièglerie, prudence, calme) |
| options.gd | `Option` + fabriques | comportements étendus dans le temps (machines à étapes) |
| decision.gd | `Decision` | génération des options candidates, utilité, choix softmax, pile d'intentions |
| rewards.gd | `Rewards` | récompenses multi-canal avec habituation et plafonds |
| social.gd | `Social` | modèle du propriétaire, attachement, requêtes issues du chat |
| mind.gd | `Mind` | orchestration, cadences, persistance, snapshot |

## 2. Perception (5 Hz) → `Beliefs`

- Candidats : `world.entities_near(pos, 16)`. Vue : champ 140° autour de la direction de
  la tête, portée 14 m le jour, 6 m la nuit (12 m pour un objet qui luit : `look.glow`),
  occultation par rayon (masque 1) de l'œil (pos + 0,4 m) vers le centre puis le haut de
  l'objet ; ≤ 24 rayons par tick (tourniquet, priorité aux proches/saillants). Toucher :
  tout objet à < 0,7 m est senti même hors champ (confiance faible).
- Percept : `{key, pos (bruit ∝ distance), features: PackedFloat32Array(14)
  (Features.appearance(look) + bruit ∝ distance et obscurité), dist, bearing, conf}`.
  L'identité d'instance (clé) est une simplification assumée du suivi d'objet : à
  documenter. `kind` et `props` ne sont JAMAIS lus.
- Sol : quelques rayons par tick dans un cône devant Lumi (4 distances) → cellules
  observées de la carte (classe de sol vue = couleur du sol arrondie à une classe,
  hauteur, eau). Les pieds sentent le sol sous Lumi (`proprio.ground`) et la vitesse
  réellement obtenue → coût appris par classe de sol.
- Ouïe : `Events.world_sound` à portée `loudness × 15 m` → événement « son » (direction,
  source si visible).
- Événements (file `Beliefs.events`, horodatés, avec saillance) : `new_thing`,
  `moved` (déplacé de > 0,5 m depuis la dernière observation), `missing` (attendu mais
  absent), `changed` (apparence changée : lueur, floraison…), `sound`, `splash`, `fled`,
  et événements du corps (`bumped`, `blocked`, `fell_in_water`, `jump_finished`).
- Concepts : `ConceptLearner.recognize(features)` à chaque nouvelle observation nette ;
  l'instance garde son concept ; noms appris attachés au concept.

## 3. Carte cognitive

- Grille 1 m (128 × 128) : connu, classe de sol vue, hauteur estimée, passable
  (probabilité), visites, dernière visite. `AStarGrid2D` (diagonales, poids) : inconnu =
  coût optimiste 1,2 ; eau profonde / pente forte / obstacle heurté = solide ; poids =
  1 / vitesse apprise de la classe de sol. Mise à jour incrémentale.
- `plan(from, to) -> PackedVector3Array` (lissé, hauteurs du sol estimé),
  `frontiers(max_n)` (cellules connues passables voisines de l'inconnu, regroupées),
  `known_fraction()`, `learned_speed(class)`.
- Lieux (`places`) : créés par l'expérience (dormir ici → « mon nid », manger ici,
  eau, belle vue…) ou nommés par le propriétaire ; position, type, visites, valence.

## 4. Besoins, émotions, personnalité

- Besoins 0..1 (1 = comblé) : énergie (−0,05/h au repos éveillé, −0,25/h en marche,
  −0,6/h en course/sauts ; +0,35/h endormi), satiété (−0,08/h ; + nutrition des effets
  mangés), confort (mouillé −, soleil / rocher tiède / lit +), social (−0,04/h sans
  message ; + par message, plus si bienveillant), stimulation (− en répétition, + nouveauté
  et progrès). Les taux sont des constantes documentées réutilisées par `OfflineSim`.
- Émotions (0..1, demi-vie, ligne de base issue de la personnalité, liste des causes
  récentes) : curiosité, joie, tristesse, surprise, frustration, calme, excitation,
  attachement (lent, jours), fatigue (≈ 1 − énergie, plus la nuit). Impulsions par
  évaluation : surprise ← erreur de prédiction des effets ; joie ← récompenses positives,
  réussite après échecs, compliments ; tristesse ← absence prolongée, pertes, échecs
  répétés ; frustration ← échecs successifs sur un même but (baisse sur réussite) ;
  excitation ← anticipation (objet nouveau, « on joue ») ; calme ← besoins comblés et
  peu d'éveil. **Habituation** : une même cause répétée produit des impulsions
  décroissantes (pas de réactions répétitives). Humeur = (valence, éveil) → `creature.mood`.
- Influence réelle sur le comportement : température du softmax (curiosité/excitation ↑,
  fatigue ↓), poids des utilités (fatigue → repos/sommeil ; tristesse → nid, propriétaire ;
  frustration → abandonner/changer de but ; joie → jeu), allure (excitation → course,
  tristesse → lent), durée d'attention, gestes spontanés.
- Personnalité : 5 traits qui dérivent lentement (± 0,002 par événement marquant,
  bornés) : beaucoup de compliments → sociabilité ↑, chutes dans l'eau → prudence ↑…

## 5. Options et décision

Option = comportement étendu (machine à étapes : naviguer → agir → observer), avec
préconditions de **corps** (jamais d'objet nommé) :
- `explore(frontière)`, `investigate(instance)` (approcher, regarder, renifler),
- `interact(instance, verbe)` (le cœur de l'expérimentation : tout couple instance ×
  verbe applicable), avec **sous-buts** automatiques par moyens-fins à partir des
  préconditions des verbes et des connaissances apprises : `pour` exige un récipient
  plein → prendre un objet appris comme « récipient » (succès de `fill` passé) → aller à
  l'eau connue → `fill` → aller à la cible → `pour` ; `throw/drop` exige un objet tenu ;
- `eat(instance)` (besoin de satiété ; choix par nutrition et goût PRÉDITS),
- `rest(lieu|instance)`, `sleep(lieu de sommeil appris, sinon sur place)`,
- `go_place(lieu)` (habitudes, retour au nid), `jump_onto(instance grimpable)`
  (paramètres par `JumpSkill`), `social(caméra)` (s'approcher de la caméra, regarder,
  faire signe — le propriétaire est « hors du monde », représenté par la caméra),
  `idle` (regarder autour, s'étirer, s'asseoir).
- Candidats (≤ 25) générés depuis les percepts, lieux, frontières, besoins et intentions.
  Utilité = Q appris (`QLearner`, φ(s) ≈ 24 caractéristiques : besoins, émotions,
  heure, nuit, distance, nouveauté, incertitude…) + soulagement des besoins prédit
  (`EffectModel`) + valeur de curiosité (nouveauté, désaccord, progrès
  d'apprentissage de la région verbe × concept) + bonus d'engagement (option en cours) +
  bonus d'habitude (fréquence passée de ce type d'option à cette heure, tirée de la
  mémoire épisodique) − coût (distance × fatigue). Choix softmax ; la raison du choix
  est gardée en texte (« je voulais savoir si ça flotte »).
- Hiérarchie des buts : immédiat (étape), court terme (option), exploratoires
  (frontières, concepts incertains), habitudes, **intentions interrompues** (pile : un
  événement saillant interrompt, l'intention est empilée avec expiration puis reprise si
  encore valide). Persistée.
- Cadence : ~1 Hz et sur événement (fin/échec d'option, événement saillant, message).
  Prédictions mises en cache par (concept, verbe, contexte) jusqu'à la mise à jour du modèle.

## 6. Récompenses et apprentissage en ligne

- À la fin de chaque option : récompense multi-canal = extrinsèque (variation des
  besoins) + intrinsèque (progrès d'apprentissage `LearningProgress`, découverte d'un
  concept/lieu, progrès de compétence) + sociale (compliment) − échecs/mouillé/frustration.
  Habituation et plafond par fenêtre de temps (anti-« reward hacking » : répéter la même
  action ne rapporte bientôt plus rien ; l'erreur brute n'est jamais récompensée).
- Chaque action → `experiences` (verbe, concept, apparence, contexte, effets, prédits,
  surprise, récompense) + échantillon pour `EffectModel` (entraînement asynchrone) ;
  `QLearner.update` (SMDP, durée réelle) ; `JumpSkill.record` après un saut.
- Épisodes : une option = un épisode (résumé déterministe en français, valence,
  importance ↑ si surprise, première fois, émotion forte) ; moments marquants →
  `Journal.note_moment`. Connaissances sémantiques par concept (effets moyens par verbe)
  → servent au dialogue et à la décision.

## 7. Interface avec le dialogue

`on_owner_message(text, intent)` : besoin social, attachement, impulsions (compliment →
joie, reproche → petite tristesse), requêtes (`come_here` → intention « aller vers la
caméra », `look`, `sleep`, `play`), `teach_name` → nom donné au concept de l'objet
d'attention (objet tenu, sinon regardé/manipulé dans les 20 dernières secondes) et
consigné au journal ; `owner_name` → mémoire sociale. `get_snapshot()` : émotions
dominantes et causes, besoins, activité et raison, lieu, heure, buts, découvertes
récentes, noms connus, connaissances par concept, nom du propriétaire, traits.

## 8. Performance

Perception ≤ 1,5 ms par tick, décision ≤ 4 ms par tick (cache), aucune écriture SQLite
par image (file de `MemoryStore`), entraînement hors du fil principal.

## 9. Interfaces internes (fixées pour un développement en parallèle)

```gdscript
class_name Beliefs extends RefCounted          # ce que Lumi croit du monde
var instances: Dictionary      # clé -> {key, concept_id, features: PackedFloat32Array, pos: Vector3,
                               #   first_seen, last_seen, seen_count, visible: bool, conf, novelty,
                               #   last_interaction, notes: Dictionary}
var concepts: ConceptLearner
var map: CognitiveMap
var places: Array              # {id, name, pos: Vector3, kind, visits, valence}
var focus_key := ""            # objet d'attention (tenu, regardé, manipulé récemment)
func visible_instances() -> Array
func known_instances(max_age_s := INF) -> Array
func instance(key: String) -> Dictionary
func add_event(type: String, key: String, pos: Vector3, salience: float, data := {}) -> void
func recent_events(window_s: float) -> Array          # {t, type, key, pos, salience, data}
func instances_of_concept(cid: int) -> Array
func nearest_known(pos: Vector3, filter: Callable) -> Dictionary
func add_place(name: String, kind: String, pos: Vector3) -> Dictionary
func nearest_place(pos: Vector3, kind := "") -> Dictionary
func set_focus(key: String) -> void
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void

class_name CognitiveMap extends RefCounted        # grille 1 m apprise
func observe_cell(x: float, z: float, ground_class: int, height: float, water_depth: float) -> void
func mark_blocked(pos: Vector3, reason: String) -> void
func record_traversal(ground_class: int, speed_ratio: float) -> void   # vitesse obtenue / voulue
func learned_speed(ground_class: int) -> float
func plan(from: Vector3, to: Vector3) -> PackedVector3Array          # vide si impossible
func frontiers(from: Vector3, max_n := 8) -> Array                    # Array[Vector3]
func visit(pos: Vector3) -> void
func known_fraction() -> float
func to_dict() -> Dictionary
func from_dict(d: Dictionary) -> void

class_name Perception extends RefCounted
func setup(world, creature, beliefs: Beliefs) -> void   # se connecte à Events.world_sound et aux signaux du corps
func tick(dt: float) -> void                           # appelé à 5 Hz par Mind
```

La classe de sol perçue est la classe de couleur du sol vu (`world.ground_at`), ce qui
revient à classer sa couleur : Lumi ne connaît ni son nom ni sa vitesse, qu'il apprend
en marchant (`record_traversal`).
