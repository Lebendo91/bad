# Journal des modifications

Format inspiré de [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/) ; numérotation
[SemVer](https://semver.org/lang/fr/).

## [0.3.0] — 2026-12-07

### Changé
- **Lumi parle dès le premier jour** (phrases simples, plus de babillage imposé) : ce qui grandit
  n'est plus la grammaire mais son monde. Elle n'est pas omnisciente : elle ne connaît que ce
  qu'elle a vu ou appris, décrit ce qu'elle ne sait pas nommer (« la chose rouge et ronde ») et le
  dit quand elle ne sait pas. Le niveau de langage ne règle plus que la longueur des réponses.

### Ajouté
- **Interaction à double sens** : quand Lumi voit de près une chose qu'elle ne sait pas nommer,
  elle te demande d'elle-même ce que c'est (une question à la fois, espacées d'au moins une
  minute) ; elle demande aussi ton prénom. Une réponse courte (« une pomme », « Paul ») suffit à
  le lui apprendre. Le modèle de langage est aussi invité à poser des questions naturelles.

## [0.2.1] — 2026-12-07

### Corrigé
- **« Il dit oui mais ne fait rien »** : les règles comprennent maintenant « va voir l'étang »,
  « approche-toi de X », « saute », « mange X » (avant : « inconnu »), sans les confondre avec
  « viens ici » ou une interdiction.
- Lieu nommé mais encore inconnu (l'étang à la première partie) : Lumi dit honnêtement qu'elle ne
  sait pas où c'est, **part le chercher** en explorant, puis y va dès qu'elle le voit.
- Une réponse du modèle qui promet une action que l'esprit ne fera pas est remplacée par une
  réponse honnête.
- Les demandes du propriétaire pèsent plus lourd que la curiosité ; « aller à » et « s'approcher »
  ne sont plus interrompus par une envie passagère.

## [0.2.0] — 2026-12-07

### Ajouté
- **Compréhension par le modèle de langage** : les règles comprennent d'abord (instantané) ; sinon
  le modèle local traduit la phrase en intention avec une sortie JSON imposée. Garde-fous : un nom
  ou un objet n'est retenu que s'il figure dans la phrase ; délai de 8 s puis repli sur les règles.
  Nouvelles demandes comprises : aller à un lieu, s'approcher d'un objet, sauter, manger.
- **Parole qui grandit** : lexique (≈ 120 premiers mots, mots entendus deux fois, noms enseignés),
  niveaux 0 (babil) à 4 (bavard), réponses contrôlées (longueur, mots connus), aussi sans modèle.
  Niveau et nombre de mots visibles dans le carnet F1.
- Outil `tools/eval_llm_nlu.gd` : sur Qwen2.5-1.5B, 39/42 phrases comprises (93 %), 2,2 s en
  moyenne ; le 3B comprend aussi bien mais répond environ 1,7 fois plus lentement.

## [0.1.0] — 2026-12-07

Première version complète de LUMI.

### Ajouté
- **Monde 3D illustré** (rendu Compatibilité OpenGL) : éclairage « fait main » en aplats, contours
  au trait irrégulier, grain de papier ; pré, forêt, étang et ruisseau, nid couvert, lanterne ;
  fleurs, baies, pommes, pommes de pin, tas de feuilles, champignons lumineux qui repoussent ;
  jour et nuit réglés sur l'heure locale ; préréglages de qualité bas, moyen, haut (choix
  automatique : moyen sur GPU Intel intégré).
- **Corps de Lumi** : déplacements physiques en 3D (Jolt), marche, course, saut, gestes, animation
  procédurale, bouche synchronisée avec le babillage.
- **Esprit autonome** : perception à 5 Hz, besoins et émotions qui orientent les choix, décisions
  par options à ~1 Hz, mémoire épisodique, sémantique et sociale, journal de la journée.
- **Apprentissage en ligne**, uniquement à partir de ce que Lumi vit : modèle des effets des actions
  (réseaux de neurones entraînés en tâche de fond), concepts d'objets, carte cognitive avec coûts
  de terrain appris, curiosité fondée sur le progrès, valeur des options (Q-learning), compétence
  de saut (politique gaussienne et RWR).
- **Mémoire durable** SQLite (WAL) : sauvegarde complète en une transaction toutes les 120 s, sur
  les moments marquants et à la fermeture ; copie de secours quotidienne ; contrôle d'intégrité et
  restauration automatique à l'ouverture.
- **Vie hors ligne** déterministe pendant l'absence (7 jours au plus) : besoins, sommeil, repas,
  repousse du monde ; épisodes marqués « simulé » ; aucun apprentissage hors ligne.
- **Dialogue** : compréhension locale des phrases simples (prénom, noms donnés aux choses et aux
  lieux, suggestions), modèle de langage local facultatif (llama-server sur 127.0.0.1) ou réponses
  de repli honnêtes tirées de l'état et de la mémoire ; bulle de parole et babillage synthétique.
- **Interface** discrète : petite fenêtre de discussion, bulle, carnet d'étude (F1, masqué par
  défaut) ; caméra en orbite à la souris ou au clavier.
- **Sons** synthétisés au démarrage (ambiance, babillage) : aucun fichier audio externe.
- **Confinement** (ADR 0007) : fichiers limités à `user://lumi/`, réseau limité à 127.0.0.1, seul
  processus lancé : llama-server, rien n'est téléchargé par l'application.
- **Outils** : `tools/setup_llm.ps1` (installation volontaire du modèle de langage sous Windows),
  `tools/setup_llm.sh` (Linux, développement), `tools/measure_perf.gd` (mesures de performance),
  préréglage d'export « Windows Desktop » (`export_presets.cfg`).
- **Tests** automatiques sans fenêtre (`tests/run_tests.sh`) et documentation : architecture,
  contrats, décisions (ADR 0001 à 0007), apprentissage, persistance, modèle de langage, export
  Windows, rapport de performances.
