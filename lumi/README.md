# Lumi

Lumi est un **petit être artificiel autonome** qui vit dans un monde 3D au style d'illustration
(aplats doux, contours au trait, grain de papier). Personne ne le pilote : il explore, touche,
goûte, se trompe, apprend de ce qu'il vit, dort la nuit, se souvient de vous et continue de vivre
(de façon simulée) quand l'application est fermée. Vous pouvez lui écrire ; il répond avec ses
mots, à partir de son état réel et de sa mémoire.

Application de bureau pour **Windows** (cible : ordinateur portable à processeur Intel Core i5 de
13e génération, 16 Go, graphique intégré Iris Xe), réalisée avec **Godot 4.7** ; elle fonctionne
aussi sous Linux pour le développement. Version actuelle : **0.2.0** ([journal](CHANGELOG.md)).

| Discussion | Carnet d'étude (F1) | La nuit |
|---|---|---|
| ![Lumi répond dans la fenêtre de discussion et dans sa bulle, près de son nid](docs/images/app_chat.jpg) | ![Le carnet d'étude affiche émotions, besoins, intention et apprentissages](docs/images/app_etude.jpg) | ![Le monde de Lumi la nuit, horloge à 22 h 30](docs/images/app_nuit.jpg) |

## Lancer Lumi

**Version Windows** : garder ensemble `Lumi.exe` et `libgdsqlite.windows.template_release.x86_64.dll`
(la mémoire de Lumi en dépend), puis double-cliquer sur `Lumi.exe`. L'exécutable n'est pas signé :
si Windows SmartScreen s'affiche, *Informations complémentaires → Exécuter quand même*. Il faut un
pilote graphique gérant OpenGL 3.3 (Iris Xe : oui). Produire l'exécutable :
[docs/build_windows.md](docs/build_windows.md).

**Depuis les sources** : installer [Godot 4.7](https://godotengine.org/download) (version standard,
pas .NET), *Importer* `lumi/project.godot`, puis *Exécuter* (F5). En ligne de commande :

```
godot --path lumi                 # application complète
godot --path lumi -- --no-llm     # sans modèle de langage (réponses de repli uniquement)
```

Au premier lancement, Lumi se réveille dans son nid ; la qualité graphique est choisie seule
(« moyen » sur un graphique Intel intégré). L'heure du monde suit l'heure de l'ordinateur.

## Modèle de langage (facultatif)

**Sans modèle**, Lumi fonctionne entièrement : il répond par des phrases simples construites à
partir de ce qu'il ressent, fait et a vécu (« repli honnête »), sans prétendre en savoir plus.

**Avec un modèle**, Lumi **comprend** mieux ce qu'on lui dit (fautes de frappe, langage oral,
demandes polies, « va au nid », « approche-toi de l'arbre ») : ses règles de français passent
d'abord, et le modèle n'est consulté que si elles ne suffisent pas, avec une sortie JSON vérifiée
(aucun mot inventé n'est retenu). Il ne fait que ce que son esprit sait faire, et dit honnêtement
quand il ne peut pas.

**Lumi apprend à parler petit à petit**, avec ou sans modèle : il commence par babiller (un ou
deux mots), retient les mots que vous lui répétez, les noms que vous lui apprenez, puis fait des
petites phrases ; au bout de quelques semaines de conversation, il parle volontiers mais
brièvement. Le modèle est bridé : il ne peut employer que les mots que Lumi connaît et les faits
qu'il a vécus. Le niveau et le nombre de mots connus s'affichent dans le carnet (F1).

Rien n'est installé ni téléchargé par Lumi :
l'installation est **volontaire**, par un script que vous lancez vous-même depuis le dossier de
Lumi (celui de `Lumi.exe`, avec le script dans `tools\`, ou le dossier `lumi/` des sources) :

```
powershell -NoProfile -ExecutionPolicy Bypass -File tools\setup_llm.ps1
```

Ce que le script télécharge :

| Quoi | D'où | Taille | Où |
|---|---|---|---|
| `llama-server` (llama.cpp, build CPU officiel Windows x64) | GitHub, « Releases » de `ggml-org/llama.cpp` | affichée par le script avant le téléchargement | `runtime\llama\` |
| Modèle par défaut : Qwen2.5-1.5B-Instruct, Q4_K_M, licence Apache 2.0 | Hugging Face, `Qwen/Qwen2.5-1.5B-Instruct-GGUF` | environ 1,1 Go | `models\` |
| ou, avec `-Model medium` : Qwen2.5-3B-Instruct, Q4_K_M, licence Qwen Research (usage non commercial) | Hugging Face, `Qwen/Qwen2.5-3B-Instruct-GGUF` | environ 2 Go | `models\` |

Le script vérifie l'empreinte SHA-256 publiée, l'en-tête GGUF du modèle et le lancement de
`llama-server` ; il ne touche ni au registre, ni au PATH, ni aux réglages de Lumi. Au démarrage
suivant, Lumi lance `llama-server` (écoute sur 127.0.0.1 uniquement) et l'arrête à la fermeture.
Désinstaller : supprimer `runtime\llama` et `models`. Sous Linux : `tools/setup_llm.sh`.
Réglages et modèles conseillés : [docs/llm.md](docs/llm.md).

## Commandes

| Action | Souris | Clavier |
|---|---|---|
| Tourner autour de Lumi | clic gauche ou droit maintenu + glisser | flèches |
| Rapprocher, éloigner la caméra | molette | Page préc. / Page suiv., `+` / `-` |
| Écrire à Lumi | clic dans le champ « Écris à Lumi… » | **Entrée** pour aller dans le champ, Entrée pour envoyer (300 caractères au plus) |
| Quitter le champ de saisie | | **Échap** (le clavier pilote de nouveau la caméra) |
| Carnet d'étude (émotions, besoins, intention, apprentissages, journal) | | **F1** (afficher / masquer) |
| Quitter | fermer la fenêtre : Lumi sauvegarde tout, puis l'application se ferme | |

Quand on ne touche à rien, la caméra revient doucement derrière Lumi.

## Données et vie privée

Tout reste sur l'ordinateur : aucun compte, aucune télémétrie, aucun envoi. La seule connexion
réseau est locale (127.0.0.1), vers `llama-server` si vous l'avez installé.

Lumi n'écrit que dans **`%APPDATA%\Lumi\lumi\`** (Linux : `~/.local/share/Lumi/lumi/`) :

- `lumi.db` (et `lumi.db-wal`) : sa mémoire — souvenirs, apprentissages, journal, état du monde
  et **les messages que vous lui écrivez** ;
- `backups\` : copies de secours (les 5 plus récentes et une par jour sur 7 jours) ;
- `logs\` : journal de Lumi (3 fichiers de 1 Mo au plus) et du serveur de langage ;
- `settings.cfg` : réglages (qualité graphique, échelle du temps, modèle de langage).

Le moteur Godot tient en plus son propre journal dans `%APPDATA%\Lumi\logs\`. Pour que Lumi reparte
de zéro, fermer l'application et supprimer (ou renommer) `%APPDATA%\Lumi\lumi\`.

## Confinement

Lumi est enfermé dans son monde ([ADR 0007](docs/adr/0007-confinement.md)) :

- il n'agit que par les verbes de son monde (aller, regarder, toucher, pousser, sauter, manger…) ;
  aucun ne touche au système, et l'apprentissage ne fait que pondérer ces verbes ;
- fichiers : uniquement `user://lumi/` ; réseau : uniquement 127.0.0.1, toute autre adresse est
  refusée ;
- le seul programme lancé est `llama-server`, avec des arguments construits par le code ; rien
  n'est téléchargé ni installé par l'application ;
- ce que produit le modèle de langage est du texte affiché, jamais exécuté.

## Comment Lumi apprend (en bref)

Lumi apprend **en continu et uniquement de ce qu'il vit** dans son monde
([docs/learning.md](docs/learning.md), [docs/architecture.md](docs/architecture.md)) :

- **effets des actions** : pour un geste (toucher, pousser, goûter, sauter sur…) et l'apparence
  d'un objet, il prédit une dizaine d'effets (bruit, lumière, goût, nourriture, dureté…) avec de
  petits réseaux de neurones entraînés en tâche de fond ; il généralise aux objets qui se ressemblent ;
- **concepts** : il regroupe les objets par apparence et retient les noms que vous lui donnez ;
- **carte du monde** : lieux, chemins et coûts du terrain appris, d'où des trajets meilleurs ;
- **curiosité** : il préfère ce qui fait progresser sa compréhension et se lasse de ce qu'il maîtrise ;
- **décisions** : la valeur de ses options s'apprend par renforcement, modulée par ses besoins et
  ses émotions ; le **saut** s'affine essai après essai.

Rien n'est appris pendant l'absence (la vie hors ligne est un résumé simulé, marqué comme tel) et
le modèle de langage n'apprend rien : il ne fait que formuler, la mémoire reste dans la base.

## Tests et mesures

```
tests/run_tests.sh            # tous les tests, sans fenêtre (bash, « godot » dans le PATH)
tests/run_tests.sh db         # seulement ceux dont le nom contient « db »
```

- Objectifs mesurables et résultats : [docs/reports/objectifs.md](docs/reports/objectifs.md).
- Performances (méthode, chiffres, ce qui reste à mesurer sur le PC cible) :
  [docs/reports/performances.md](docs/reports/performances.md), outil `tools/measure_perf.gd`.

## Limites connues

- **Performances sur l'Iris Xe non mesurées** : les mesures de la version 0.1.0 ont été faites
  sans GPU (rendu logiciel) ; la fluidité sur le PC cible reste à vérifier (procédure dans le
  [rapport de performances](docs/reports/performances.md)).
- **Exécutable Windows préparé sous Linux** : contenu et dépendances vérifiés, mais pas encore
  lancé sous Windows ; il n'est pas signé (avertissement SmartScreen).
- **Modèle de langage** essayé dans l'environnement de préparation avec Qwen2.5-1.5B-Instruct
  (Q4_K_M, 4 fils de processeur) : mesures dans [docs/llm.md §9](docs/llm.md). Un petit modèle peut
  se tromper d'intention ou mal accorder ; Lumi ne lui confie que la compréhension (vérifiée) et la
  formulation.
- **Mémoire** : les souvenirs (épisodes, journal) ne sont jamais effacés ; seules les traces brutes
  sont élaguées chaque jour (expériences au-delà des 20 000 plus récentes, métriques de plus de
  60 jours). Croissance mesurée : quelques centaines de lignes par heure de vie active.
- **Petit à-coup aux sauvegardes complètes** : ≈ 35 ms sur le fil principal toutes les 10 min, lors
  d'un moment marquant et à la fermeture ; les sauvegardes courantes (toutes les 2 min) prennent
  ≈ 9,5 ms (mesures sans GPU, voir le rapport de performances).
- **Fermeture brutale** (plantage, fin de tâche) : les expériences et le journal sont écrits
  toutes les 5 s, mais l'état complet (pose, esprit, monde) peut revenir jusqu'à 120 s en arrière,
  et les croyances (objets vus, carte apprise) jusqu'à 10 min.
  Une coupure de courant peut perdre les toutes dernières écritures (SQLite en mode WAL,
  `synchronous = NORMAL`) sans abîmer la base ; ce cas n'a pas été essayé.
- **Comportement encore perfectible** : Lumi choisit souvent d'examiner ou de toucher (plus de la
  moitié de ses choix) et saute rarement de lui-même ; son saut s'améliore quand il s'y exerce.
- **Vie hors ligne simplifiée** : 7 jours au plus, Lumi ne se déplace pas pendant l'absence et
  n'apprend rien.
- **Réglages par fichier** seulement (`settings.cfg`, aucun écran de réglages) ;
  `graphics/show_fps` n'a encore aucun effet.
- **Français uniquement** (interface, compréhension, réponses).
- La base n'est pas chiffrée ; rien n'empêche d'ouvrir Lumi deux fois en même temps : à éviter,
  les deux fenêtres écriraient dans la même mémoire.

## Documentation

[Architecture](docs/architecture.md) · [Contrats entre modules](docs/contracts.md) ·
[Décisions (ADR)](docs/adr/) · [Esprit](docs/mind_spec.md) · [Apprentissage](docs/learning.md) ·
[Persistance](docs/persistence.md) · [Modèle de langage](docs/llm.md) ·
[Export Windows](docs/build_windows.md)

## Crédits

Moteur [Godot](https://godotengine.org) (MIT) ; extension
[godot-sqlite](https://github.com/2shady4u/godot-sqlite) (MIT, `addons/godot-sqlite/LICENSE.md`) ;
police Delius (SIL Open Font License, `assets/fonts/OFL-Delius.txt`). Installés seulement si vous
le choisissez : llama.cpp (MIT) et le modèle de langage (licence indiquée ci-dessus).
