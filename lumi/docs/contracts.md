# LUMI — Contrats entre modules

Ce document fixe les interfaces publiques entre les systèmes. Chaque module peut être
développé et testé seul tant qu'il respecte ces contrats. L'architecture générale est
décrite dans `architecture.md` ; ce fichier fait foi pour les noms et signatures.

## 0. Conventions communes

- Godot 4.7, GDScript typé, indentation par tabulations, `class_name` pour les classes
  réutilisables. Commentaires, journaux et textes visibles en **français**.
- Aucun fichier d'art externe : maillages, textures et sons sont **procéduraux**
  (seule exception : la police Delius, OFL). Pas de placeholder « cube gris ».
- Rendu **Compatibility** (OpenGL 3.3, Iris Xe). Matériaux : uniquement ceux de
  `src/render/materials.gd` (`Mats.toon`, `Mats.glowing`, `Mats.outline`…) ou des
  shaders qui incluent `lumi_common.gdshaderinc`. Couleurs : valeurs sRGB de `Palette`
  passées en couleurs de sommet ou en `vec4` (jamais `source_color`) ; un shader écrit
  `ALBEDO = lumi_out(col)`. Maillages via `MeshKit` (enroulement CW, normales lissées,
  alpha de sommet = poids de balancement au vent).
- Unités : mètres, secondes, Y vers le haut, nord = −Z, est = +X. Le monde couvre
  x, z ∈ [−64, 64] ; zone praticable ≈ |x|, |z| < 56.
- Couches physiques : 1 = décor statique et sol, 2 = objets mobiles, 4 (bit 3) = Lumi.
- Temps du monde : `SimClock.world_time` (secondes locales, float). Ne jamais utiliser
  l'horloge système pour la logique du monde (seulement `SimClock`).
- Journalisation : `Log.info(tag, msg)` / `Log.warn` / `Log.error` / `Log.debug`.
- Bus d'événements : autoload `Events` (`src/core/events.gd`).
- Réglages : autoload `Config` (`Config.get_value(section, key)`, `Config.quality()`).
- **Vérité du monde vs perception** : `WorldEntity.kind`, `props` et toute fonction de
  `WorldLayout` sont la vérité physique. L'esprit (`src/mind/`) n'y accède **jamais**
  directement : seulement via `Perception` (apparence bruitée, champ de vision,
  occultation) et via les effets observés renvoyés par `WorldRules`.
- **Sécurité (spécification §15)** : aucun accès au système de fichiers hors
  `user://lumi/` et du dossier du projet ; aucune exécution de commande, sauf le
  lancement du serveur de langage local par `src/dialogue/llm_server.gd` (chemin
  d'exécutable fixé par la configuration, arguments construits par le code, jamais par
  le modèle) ; réseau limité à `127.0.0.1` ; aucun téléchargement, aucune installation.
  Rien de ce que produit le modèle de langage ou l'apprentissage n'est exécuté.

## 1. Arborescence

```
src/core/       log, config, sim_clock, events, mathx               (existant)
src/render/     palette, materials, mesh_kit, shaders/             (existant)
src/audio/      synth, sound_bank (existant), ambience, babble
src/world/      world_layout, terrain, prop_meshes, world_entity, entity_factory,
                world_rules (existant), world, fx_layer, ambient_life, day_night
src/creature/   creature, creature_body, creature_animator
src/camera/     camera_rig
src/mind/       mind, perception, cognitive_map, concepts, curiosity, emotions, needs,
                decision, options, rewards, social
src/learning/   mlp, effect_model, replay_buffer, q_learner, jump_skill, progress
src/memory/     lumi_db, memory_store, journal, persistence, offline_sim
src/dialogue/   dialogue, llm_server, llm_client, prompt_builder, nlu, fallback_talk
src/ui/         chat_panel, speech_bubble, insight_panel
src/main.gd     assemblage et cycle de vie
tests/unit/     test_*.gd (étendent LumiTest), lancés par tests/run_tests.sh
tools/          import.sh, scripts d'installation et d'export
```

## 2. Monde — `World` (`src/world/world.gd`, `class_name World extends Node3D`)

Construction : `world.build(quality: Dictionary)` (synchrone, < 3 s). Placement
déterministe (graine fixe) : mêmes clés d'objets à chaque lancement.

Membres publics :
- `terrain: Terrain`, `rules: WorldRules`, `sounds: SoundBank`, `fx: FxLayer`,
  `ambient: AmbientLife`, `day_night: DayNight`
- `entities: Dictionary` — clé (String) → `WorldEntity` (présents et absents)
- `signal entity_splashed(key: String)`, `signal entity_spawned(key: String)`,
  `signal entity_removed(key: String)`

Requêtes :
- `entities_near(pos: Vector3, radius: float) -> Array[WorldEntity]` (présents seulement)
- `entity_by_key(key: String) -> WorldEntity` (null si inconnu)
- `entity_of_collider(o: Object) -> WorldEntity` (via la méta `entity_key` du corps)
- `raycast(from: Vector3, to: Vector3, mask := 1 | 2) -> Dictionary` (résultat de
  `intersect_ray`, vide si rien)
- `height_at(x, z) -> float`, `ground_at(x, z) -> int` (`WorldLayout.Ground`),
  `water_depth_at(x, z) -> float`, `near_water(pos, radius) -> bool`
- `spawn_point() -> Vector3` — position de réveil de Lumi (dans le nid, près du lit)
- `walkable_bounds() -> Rect2`

Actions physiques et effets (appelés par `WorldRules`, le corps ou l'ambiance) :
- `play_sound(kind: String, pos: Vector3, loudness: float)` — joue un son de la banque
  ET émet `Events.world_sound(pos, loudness, kind)`
- `add_ripple(x: float, z: float, strength: float)` — rond dans l'eau
- `footstep(pos: Vector3, ground: int, loudness: float)` — son de pas selon le sol
- `puff(pos, color, count := 8)`, `sparkle(pos)`, `scatter_leaves(e)`,
  `shake_visual(e, strength)`, `pour_visual(actor: Node3D, target: WorldEntity)`,
  `set_lantern_lit(e, lit)`, `refresh_entity_visual(e)`, `frog_flee(e, from_pos)`
  (coroutine), `spawn_entity(kind, pos) -> WorldEntity`, `consume_entity(e)`
- Les objets mobiles flottent ou coulent selon `props.buoyancy`, dérivent dans le
  courant du ruisseau, déclenchent `entity_splashed` en entrant dans l'eau.

Vie du monde et persistance :
- `update_world(now: float)` — repousse déterministe (fleurs, baies, pommes, pommes de
  pin, tas de feuilles, champignons lumineux, objets perdus rapportés au rivage). Appelée
  toutes les 30 s de temps du monde, et une fois par la simulation hors ligne.
- `to_save() -> Dictionary` / `from_save(d: Dictionary)` (JSON-compatible).

Objets vivants (`AmbientLife`) : grenouilles et papillons sont des `WorldEntity`
(`props.alive = true`, `props.skittish = true`) : toucher/pousser/prendre les fait fuir.

Autres membres : `register_entity(e: WorldEntity)` (ajoute à `entities` et à l'index
spatial ; utilisé par `AmbientLife`), `set_camera_position(p: Vector3)` (masque le toit
du nid quand la caméra passe dessous), `night() -> float` (0 jour … 1 nuit).

### 2.1 Sous-systèmes du monde (instanciés par `World.build`)

`World` les charge par chemin s'ils existent (`ResourceLoader.exists`) et les garde dans
des variables non typées (`fx`, `ambient`, `day_night`, `ambience`), ce qui permet de
les développer séparément. Chacun est ajouté comme enfant du monde.

- `FxLayer extends Node3D` (`src/world/fx_layer.gd`) — particules dessinées, une seule
  MultiMesh mise à jour sur le CPU (≤ 256 particules) :
  `puff(pos: Vector3, color: Color, count := 8)`, `sparkle(pos: Vector3, count := 8)`,
  `leaves(pos: Vector3, count := 10, spread := 1.0)`,
  `drops(from: Vector3, to: Vector3, count := 10)`, `splash(pos: Vector3, strength: float)`,
  `seeds(pos: Vector3, count := 12)`.
- `AmbientLife extends Node3D` (`src/world/ambient_life.gd`) — grenouilles et papillons
  (entités vivantes), lucioles la nuit (décor) : `setup(world, quality: Dictionary)`,
  `flee(e: WorldEntity, from_pos: Vector3)` (coroutine, ≈ 0,8 s), `to_save()`,
  `from_save(d)`.
- `DayNight extends Node3D` (`src/world/day_night.gd`) — crée son `WorldEnvironment`
  (ciel `sky.gdshader`), pilote les variables globales des shaders depuis `SimClock`
  (soleil/lune, couleurs, brume, nuit, vent, lanterne) : `setup(world)`,
  `night: float`, `daylight: float`, `wind: float`, `force_hours(h: float)` (tests et
  captures ; −1 rend la main à l'horloge), `set_lamp(pos: Vector3, on: bool)`.
- `Ambience extends Node3D` (`src/audio/ambience.gd`) — vent, ruisseau (source qui suit
  le point du ruisseau le plus proche de l'auditeur), grillons la nuit, oiseaux le jour,
  coassements au crépuscule : `setup(world)`, `set_listener(n: Node3D)`, et
  `static func ensure_buses()` qui crée au besoin les bus audio « Ambience », « SFX »,
  « Voice » (idempotent).

## 3. Corps — `Creature` (`src/creature/creature.gd`, `class_name Creature extends CharacterBody3D`)

Lumi mesure ≈ 0,5 m. Couche 4, masque 1 | 2. `setup(world: World)` avant usage.

Locomotion (non bloquante, fin signalée par signal) :
- `follow_path(points: PackedVector3Array, pace := "walk") -> void` — pace ∈
  {"walk", "run", "sneak"} ; évitement local simple ; sur obstacle :
  `blocked(pos, reason)` puis arrêt (reason ∈ "mur", "pente", "eau profonde",
  "objet", "bord du monde")
- `go_to(target: Vector3, pace := "walk", stop_dist := 0.35)` — trajet direct
- `stop()`, `face_toward(p: Vector3)`, `look_at_point(p: Vector3, duration := 1.5)`
- `jump(dir: Vector3, power: float, lift: float) -> void` — saut paramétré (dir
  horizontal normalisé, power ∈ [0,1] vitesse horizontale, lift ∈ [0,1] vitesse
  verticale). Signal `jump_finished(result: Dictionary)` :
  `{start, end, landed_on: "ground"|"water"|<clé d'objet>, height_gain, fell: bool}`
- `sit_down()`, `sit_on(e: WorldEntity)`, `lie_down()`, `stand_up()`,
  `sleep()`, `wake_up()`

Gestes et actions sur les objets :
- `perform(verb: String, target: WorldEntity, params := {}) -> Dictionary`
  (coroutine) : vérifie la portée (≤ 0,55 m + rayon de l'objet, sinon
  `{"fail": "trop loin"}`), joue le geste, appelle `world.rules.act(...)`, renvoie le
  résultat de `WorldRules` (vecteur `v` de 10 effets, `events`, `fail`).
- `held: WorldEntity` (null si mains vides), `hold(e)`, `release_held(velocity)`
- `play_gesture(name: String)` — "wave", "nod", "shake_head", "shrug", "hop",
  "stretch", "yawn", "look_around", "spin", "surprise", "happy_bounce", "sad_slump",
  "shiver", "sniff_air", "point", "clap"
- `speak(duration: float)` / `set_mouth_level(level: float)` — bouche pilotée par le
  babillage (phase F)

État lu par l'esprit (proprioception — légitime) :
- `get_proprio() -> Dictionary` : `{pos, vel, on_floor, in_water, water_depth,
  wet (0..1), ground (int sous les pieds), holding (clé ou ""), pose
  ("stand"|"walk"|"run"|"jump"|"sit"|"lie"|"sleep"|"act"), stuck (bool)}`
- `mood: Dictionary` — écrit par l'esprit (≈ 5 Hz) et lu par l'animateur :
  `{valence, arousal, joy, sadness, surprise, curiosity, frustration, calm,
  excitement, attachment, fatigue}` (0..1, valence −1..1)
- Signaux : `arrived(ok: bool, reason: String)`, `blocked(pos, reason)`,
  `jump_finished(result)`, `stepped(ground: int)`, `fell_in_water()`,
  `bumped(key: String, impulse: float)`

Animation (`CreatureAnimator`) : procédurale, par couches (locomotion, respiration,
regard, émotions, gestes, visage) avec continuité corporelle : aucune pose ne « saute ».

## 4. Caméra — `CameraRig` (`src/camera/camera_rig.gd`, `extends Node3D`)

`setup(target: Node3D, world: World)`. Orbite troisième personne : clic droit ou
gauche maintenu + glisser = orbite, molette = zoom (2–14 m), suit Lumi en douceur,
évite le sol et les gros obstacles, recadre doucement quand Lumi se déplace. Aucune
interface visible. Expose `camera: Camera3D`.

## 5. Esprit — `Mind` (`src/mind/mind.gd`, `class_name Mind extends Node`)

`setup(world: World, creature: Creature, store: MemoryStore)`.
Cadences : perception 5 Hz, émotions/besoins 5 Hz, décision ≈ 1 Hz (événementielle),
apprentissage hors du fil principal (`WorkerThreadPool`).
- `get_snapshot() -> Dictionary` — émotions, besoins, intention en cours, objectifs,
  derniers événements marquants, connaissances (noms appris) : sert au dialogue et au
  panneau d'étude.
- `on_owner_message(text: String, intent: Dictionary)` — mémoire sociale, attachement,
  requêtes (« viens », « regarde », « c'est une pomme » → nom appris).
- `to_save() -> Dictionary` / `from_save(d)` pour l'état non stocké en tables.

## 6. Apprentissage (`src/learning/`, sans dépendance au monde)

- `Mlp` : perceptron multicouche (PackedFloat32Array, Adam, sérialisable).
- `EffectModel` : ensemble de 3 `Mlp` (entrée : apparence 14 d + verbe one-hot 13 d +
  contexte ; sortie : 10 effets), `predict(x) -> {mean, disagreement}`,
  `train_async(batch)`, `error_history()`.
- `ReplayBuffer`, `QLearner` (approximation linéaire, SMDP, traces), `JumpSkill`
  (politique gaussienne contextuelle + régression pondérée par la récompense),
  `LearningProgress` (progrès par région de l'espace : base de la curiosité).
- Chaque module : `to_dict()` / `from_dict()`.

## 7. Mémoire et persistance (`src/memory/`)

- `LumiDB` : enveloppe SQLite (WAL, transactions, `integrity_check`, sauvegardes
  tournantes dans `user://lumi/backups/`, restauration automatique si corruption).
- `MemoryStore` : API de haut niveau — épisodes, concepts, instances d'objets vus,
  expériences (verbe/objet/effets), lieux, compétences et essais, mémoire sociale,
  messages, journal, métriques, état sérialisé (`meta`).
- `Persistence` : chargement au démarrage, sauvegarde auto (2 min + événements
  marquants + fermeture), calcul du temps écoulé, appel de `OfflineSim`.
- `OfflineSim` : simulation **déterministe et légère** de l'absence (besoins, sommeil,
  repousse du monde) ; produit un résumé marqué « simulé » ; **aucun apprentissage**
  pendant l'absence.
- Fichiers : `user://lumi/lumi.db`, `user://lumi/backups/`, `user://lumi/logs/`.

## 8. Dialogue (`src/dialogue/`) et interface (`src/ui/`)

- `Dialogue.send(text)` : compréhension en deux étages (`Nlu` par règles d'abord, puis
  `LlmNlu` par le modèle si les règles ne suffisent pas ; même format de résultat) → mise à
  jour de l'esprit (`on_owner_message(text, intent) -> {request, request_ok, request_why, …}`)
  → réponse via le modèle local (llama-server sur 127.0.0.1, API compatible OpenAI) bridée par
  le niveau de langage (`Language`), ou, à défaut, via `FallbackTalk` simplifié au niveau
  (réponses honnêtes tirées de l'état et de la mémoire). La mémoire reste indépendante du
  contexte du modèle. Détails : [llm.md §9](llm.md).
- Signaux `Events.lumi_said`, `speech_started`, `speech_finished`, `thinking_changed`.
- `ChatPanel` : petite fenêtre (Entrée pour envoyer, échanges récents, historique
  déroulant), discrète. `SpeechBubble` : bulle au-dessus de la tête, disparaît après un
  délai. Babillage synthétique (pas de synthèse vocale), bouche synchronisée.
- Pas de microphone, pas de reconnaissance vocale, pas de tableau de bord envahissant
  (le panneau d'étude F1 est masqué par défaut).

## 9. Tests

- `tests/unit/test_<module>.gd` étend `LumiTest` (`tests/lib/lumi_test.gd`) ; redéfinir
  `run()` ; vérifier avec `check(cond, "description")`.
- Après ajout d'un fichier `class_name` : `tools/import.sh` (verrouillé, plusieurs agents
  peuvent travailler en parallèle). Lancer : `tests/run_tests.sh [filtre]`.
- Un test qui a besoin du rendu : `xvfb-run -a -s "-screen 0 1280x720x24" godot --path .
  --rendering-driver opengl3 --audio-driver Dummy ...` (Mesa llvmpipe : lent, mais
  fidèle au pipeline Compatibility). Captures dans `tests/out/` (non versionné).
- `--fixed-fps 60` permet de simuler plus vite que le temps réel dans les tests.
