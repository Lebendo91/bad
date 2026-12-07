# LUMI — Rapport de performances (version 0.1.0)

Mesures du 7 décembre 2026, faites avec `tools/measure_perf.gd`. **Seuls des chiffres réellement
mesurés figurent ici, chacun avec son contexte.** Les images par seconde ont été mesurées en rendu
**logiciel** (aucun GPU) : elles ne disent rien des performances de l'Iris Xe du PC cible ; ce qui
reste à mesurer là-bas, et comment, est décrit au §12.

## 1. Conditions de mesure

| | |
|---|---|
| Machine | conteneur Linux, Intel Xeon 2,3 GHz, 4 fils, 15 Go de RAM, **sans GPU** |
| Rendu (mesures avec fenêtre) | Xvfb 1280 × 720, Mesa 25.2.8 **llvmpipe** (OpenGL exécuté par le processeur, sur les mêmes 4 fils que le jeu), pilote `opengl3` : même chemin de rendu (Compatibilité) que sur le PC cible |
| Mesures sans fenêtre | `--headless` (aucun rendu) et `--fixed-fps 60` : chaque image vaut 1/60 s de jeu, calculée aussi vite que possible |
| Godot | 4.7.2 compilé depuis les sources, **binaire éditeur** (vérifications de débogage actives : un peu plus lent que l'exe exporté) |
| Code mesuré | commit `4072bf7` ; la longue vie, les relances et l'essai kill -9 incluent en plus des retouches en cours de l'esprit (`mind.gd`, `options.gd`, environ 60 lignes) faites en parallèle par un autre chantier |
| Données | bases jetables sous `user://lumi/test/perf/`, sans modèle de langage (`use_llm = false`) |
| Qualité | « auto » détecte llvmpipe et choisit **bas** (échelle de rendu 0,7, 30 i/s au plus) ; mesure refaite en **moyen** (préréglage choisi pour l'Iris Xe) sans limite d'images |
| Charge | aucune autre tâche lourde pendant les mesures (lancées après la fin de la compilation du modèle d'export Windows) |

Commandes (depuis `lumi/`) :

```
X="xvfb-run -a -s '-screen 0 1280x720x24' godot --path . --rendering-driver opengl3 --audio-driver Dummy"
H="godot --headless --path . --audio-driver Dummy --fixed-fps 60"
$X -s res://tools/measure_perf.gd -- --mode=fps --seconds=60                              # §2 à §7
$X -s res://tools/measure_perf.gd -- --mode=fps --seconds=60 --quality=medium --uncapped  # §2 à §7
$H -s res://tools/measure_perf.gd -- --mode=life --minutes=30 --db=vie                    # §6 à §8
$X -s res://tools/measure_perf.gd -- --mode=absence --days=0 --db=vie                     # §2, §7
$X -s res://tools/measure_perf.gd -- --mode=absence --days=7 --db=vie                     # §2, §7, §8
$H -s res://tools/measure_perf.gd -- --mode=stress --db=kill --marker=<fichier>  (puis kill -9)
$H -s res://tools/measure_perf.gd -- --mode=verify --db=kill --marker=<fichier>           # §9
```

Chaque mode écrit tous ses chiffres dans `user://lumi/test/perf/<mode>.json`.

## 2. Démarrage jusqu'au signal `booted`

Temps mesuré du démarrage du moteur (`Time.get_ticks_msec()`, origine au lancement du processus)
jusqu'au signal `booted` de `main.gd` ; « dont application » : de l'ajout de `scenes/main.tscn`
à `booted` (le reste est l'initialisation du moteur, ≈ 0,37 s).

| Scénario | Contexte | Jusqu'à `booted` | dont application |
|---|---|---|---|
| Premier lancement, base neuve, qualité bas | Xvfb + llvmpipe | 2,67 s | 2,30 s |
| Premier lancement, base neuve, qualité moyen | Xvfb + llvmpipe | 2,51 s | 2,14 s |
| Premier lancement, base neuve | sans fenêtre | 2,32 s | 2,13 s |
| Relance ordinaire (base après 30 min de vie, absence de quelques secondes) | Xvfb + llvmpipe | 2,79 s | 2,43 s |
| Relance après **7 jours** d'absence (vie hors ligne de 168 h simulée) | Xvfb + llvmpipe | 2,70 s | 2,30 s |

La simulation de 7 jours d'absence ne se voit pas dans le temps de démarrage (écart dans le bruit de
mesure) ; elle a produit 21 épisodes et 21 lignes de journal marqués « simulé ».

Détail du premier lancement (journal, qualité bas) : construction du monde 1,45 s, dont génération
du terrain 1,08 s et placement des objets 0,23 s ; première sauvegarde 10,9 ms ; copie de secours
quotidienne 105 ms (272 Ko). Le terrain est donc l'essentiel de l'attente derrière l'écran
« Lumi se réveille… ».

## 3. Images par seconde et temps d'image (60 s, rendu logiciel)

Fenêtre 1280 × 720, Lumi livré à lui-même, caméra automatique. Intervalle réel entre deux images
mesuré à chaque image pendant 60 s, après 2 s de mise en route.

| | Qualité bas (auto ici) | Qualité moyen, sans limite |
|---|---|---|
| Échelle de rendu, MSAA | 0,7, sans | 0,85, 2× |
| Limite d'images/s | 30 (non atteinte) | aucune |
| Synchronisation verticale | sans effet sous Xvfb | désactivée |
| **Images/s** | **11,9** (714 images) | **9,2** (549 images) |
| Temps d'image moyen / médian / 95e centile / max | 84 / 81 / 118 / 163 ms | 109 / 105 / 165 / 252 ms |

**Non représentatif de l'Iris Xe** : llvmpipe calcule l'image avec le processeur, sur les mêmes
4 fils que le jeu ; un GPU intégré moderne est sans commune mesure. Ces chiffres montrent seulement
que l'application tourne de bout en bout sans GPU, et l'écart entre les deux préréglages.

## 4. Appels de dessin et géométrie

Indépendants du GPU pour une scène donnée : **ces chiffres valent pour le PC cible** (même préréglage).

| Par image (moyenne, maximum) | Qualité bas | Qualité moyen |
|---|---|---|
| Appels de dessin | 215 (max 316) | 213 (max 344) |
| Objets dessinés | 225 | 223 |
| Primitives (triangles) | 487 000 | 486 000 |

Environ 200 à 350 appels de dessin, c'est peu pour le rendu Compatibilité. Le demi-million de
triangles par image est le poste à surveiller sur l'Iris Xe ; le préréglage n'y change presque
rien (la densité d'herbe passe de 0,35 à 0,7 pour un nombre de triangles quasi identique).

## 5. Mémoire

| Après 60 s de vie | Qualité bas | Qualité moyen |
|---|---|---|
| Mémoire statique de Godot (`OS.get_static_memory_usage`, pic) | 91 Mo (pic 111) | 91 Mo (pic 111) |
| Mémoire résidente du processus (VmRSS, pic VmHWM) — pilote logiciel compris | 391 Mo (pic 420) | 465 Mo (pic 465) |
| Mémoire vidéo (`RENDER_VIDEO_MEM_USED` : textures + tampons) | 25,5 Mo | 37,4 Mo |
| Objets / nœuds | 3 255 / 838 | 3 260 / 838 |

La mémoire résidente comprend llvmpipe (compilateur LLVM et images calculées en mémoire
centrale) ; sur Windows avec un pilote Intel, elle sera différente. La mémoire statique n'est
suivie que par les binaires de débogage (éditeur) : l'exe exporté renvoie 0.

## 6. Coût de l'esprit (fil principal)

Chronométrage interne de `Mind._process` (`mind.stats()`). La mesure de référence est la longue
vie sans fenêtre (60 i/s fixes : chaque image représente 1/60 s comme sur le PC cible) ; avec
rendu logiciel, à 9–12 i/s, chaque image porte plus de travail et la moyenne par image monte.

| | 30 min de vie, sans fenêtre, 60 i/s fixes | 60 s, Xvfb, qualité bas | 60 s, Xvfb, qualité moyen |
|---|---|---|---|
| **Moyenne par image** | **0,13 ms** (108 000 images) | 0,81 ms | 0,93 ms |
| Pire image | 16,4 ms | 6,7 ms | 19,2 ms |
| Perception (5 Hz), par passage | 0,99 ms (9 000 passages) | 1,18 ms | 1,08 ms |
| Décision, par passage (moyenne / max) | 1,16 / 7,7 ms (1 973 passages) | 1,96 / 5,1 ms | 1,82 / 16,1 ms |
| Génération des options, par passage | 2,4 ms | 2,1 ms | 2,3 ms |
| Temps total de l'esprit | 14,0 s pour 1 800 s de jeu (0,8 % d'un cœur) | | |

Pendant la longue vie : 171 options choisies, 53 entraînements du modèle d'effets (en tâche de
fond, hors de ce chronométrage), 32 concepts, 41 % du monde connu. La longue vie a tourné
**20 fois plus vite que le temps réel** (1 800 s de jeu en 90 s), sans rendu.

## 7. Sauvegarde complète (`save_all`) et copies de secours

Dix `save_all` consécutives (une par image), durée mesurée par `Persistence.last_save_ms`
(une transaction : monde, créature, esprit avec ses modèles appris, horloge, méta).

| Base | Instantané de l'esprit (JSON) | Moyenne | Max |
|---|---|---|---|
| Neuve (premier lancement), Xvfb, qualité bas | 204 Ko | 17,7 ms | 18,6 ms |
| Neuve, Xvfb, qualité moyen | 204 Ko | 19,5 ms | 26,2 ms |
| Après 30 min de vie, sans fenêtre | 434 Ko | 45,5 ms | 55,9 ms |
| Relance de cette base, Xvfb | 435 Ko | 49,1 ms | 71,7 ms |
| Après 7 jours d'absence, Xvfb | 435 Ko | 44,9 ms | 70,6 ms |

La durée suivait la taille de l'instantané de l'esprit, réécrit en entier à chaque sauvegarde sur
le fil principal ; le profilage a montré que les **croyances** (objets vus, carte, concepts :
≈ 200 Ko de JSON) en coûtaient l'essentiel (≈ 22 ms de conversion + autant de sérialisation).

**Correctif (après ces mesures)** : les croyances sont rangées dans leur propre instantané
(`mind_beliefs`), écrit seulement lors d'une sauvegarde complète (fermeture, moment marquant, et une
sauvegarde automatique sur cinq, soit toutes les 10 min). Mesure après correctif, après 10 min de
vie, sans fenêtre (Xeon 4 fils) :

| Sauvegarde | Durée |
|---|---|
| automatique légère (4 sur 5, toutes les 120 s) | 9,2 à 9,5 ms |
| complète (1 automatique sur 5, moment marquant, fermeture) | 33,8 à 37,7 ms |

Le budget « écriture groupée < 10 ms » est donc tenu pour les sauvegardes courantes ; il reste un
à-coup de 2 images environ toutes les 10 min et lors des moments marquants (au plus toutes les 30 s).
Une fermeture brutale peut faire revenir les croyances jusqu'à 10 min en arrière (le reste : 120 s).
Copie de secours quotidienne (`VACUUM INTO`) : 105 ms pour 272 Ko au premier lancement (création
du dossier comprise), 4,3 à 4,7 ms pour 712 Ko ensuite.

## 8. Taille de la base après une longue vie

| Moment | `lumi.db` (après fermeture, WAL vidé) | Copies de secours |
|---|---|---|
| Premier lancement | 0,54 Mo | 1 (0,27 Mo) |
| Après 30 min de vie | 1,09 Mo | 1 (0,27 Mo) |
| Après une relance puis 7 jours d'absence simulée | 1,11 Mo | 3 (1,64 Mo, dont 2 copies faites par la mesure) |

Contenu après 30 min : 166 épisodes, 115 expériences, 74 objets vus, 7 concepts, 25 lignes de
journal, 203 métriques, 4 instantanés ; la semaine d'absence ajoute 21 épisodes et 21 lignes de
journal (+0,02 Mo). Aucune de ces tables n'est jamais élaguée par le code : la base grossit avec
l'usage. Au rythme de cette première demi-heure, cela donne de l'ordre de 1 Mo par heure d'usage,
dont une part ponctuelle (l'instantané de l'esprit est passé de 204 à 434 Ko) : **extrapolation**
à confirmer par une mesure sur plusieurs jours. Pendant l'exécution, le fichier WAL peut atteindre
quelques Mo (point de contrôle automatique de SQLite, plafonné à 8 Mo) ; il est vidé à la fermeture.

## 9. Fiabilité de la sauvegarde : processus tué pendant qu'il écrit

Mode `stress` : l'application complète tourne (sans fenêtre) et écrit sans arrêt, à chaque image
200 expériences vidées en une transaction (`MemoryStore.flush`) et, une image sur quatre, une
sauvegarde complète ; **après** chaque validation, une ligne « sauvegardes expériences » est
ajoutée à un fichier témoin (`flush` du fichier). Le processus est tué par `kill -9` à un instant
tiré au hasard (1,0 à 3,8 s après le début des écritures), puis le mode `verify` rouvre la base.
Dix cycles enchaînés sur la même base (412 200 expériences et 527 sauvegardes au total).

| Critère | Résultat |
|---|---|
| Part du temps passée dans une écriture au moment des kills | 82 à 89 % |
| Ouverture sans restauration depuis une copie de secours | 10 / 10 |
| `PRAGMA integrity_check` = ok | 10 / 10 |
| Instantanés monde, créature, esprit, horloge relisibles | 10 / 10 |
| Données présentes jusqu'à la dernière validation notée | 10 / 10 (2 fois, le lot validé juste avant le kill, pas encore noté, était aussi présent) |
| L'application redémarre sur la base tuée (cycle suivant) | 9 / 9 |

Portée : un `kill -9` laisse au système les écritures déjà faites ; une **coupure de courant** est
plus sévère (avec WAL et `synchronous = NORMAL`, les dernières transactions peuvent être perdues,
sans corruption) : non essayée. Dans l'usage normal, ce qui est vidé toutes les 5 s (expériences,
journal, métriques) survit ; l'état complet peut revenir jusqu'à 120 s en arrière.

## 10. Modèle de langage

**Non mesuré** : aucun modèle n'est installé dans l'environnement de préparation (aucun
téléchargement n'y a été fait). Le mode `--mode=llm` de l'outil mesure, sur le PC cible, le temps
de démarrage de `llama-server`, la requête d'échauffement et le temps de réponse de 1 à 6 messages
(moyenne, médiane, max), en signalant les réponses de repli. Vérifié ici seulement dans le cas sans
modèle : l'outil s'arrête avec le code 2 et la raison (« llama-server introuvable »). Les ordres de
grandeur de `docs/llm.md` §5 restent des estimations.

## 11. Comparaison au budget (architecture §11)

| Poste | Budget | Mesuré | Verdict |
|---|---|---|---|
| Rendu | 60 i/s en moyen à 1080p sur Iris Xe | 9–12 i/s en rendu logiciel, 1280 × 720 | **non vérifiable ici** ; ~215 appels de dessin et ~490 000 triangles par image |
| Perception + décision + carte | < 1,5 ms par image en moyenne | 0,13 ms par image à 60 i/s ; passages de 1 à 2,4 ms | tenu (pointes isolées à 16 ms) |
| Apprentissage | fils de travail | entraînements en `WorkerThreadPool` | conforme |
| LLM | 1,5–3 Go, 4 fils | — | non mesuré |
| Base de données | quelques Mo après des semaines ; écriture groupée < 10 ms | 1,1 Mo après 30 min + 7 jours ; après correctif, `save_all` ≈ 9,5 ms (légère) et ≈ 35 ms (complète, toutes les 10 min) | tenu pour les sauvegardes courantes ; élagage quotidien ajouté |

## 12. Ce qui reste à mesurer sur le PC cible, et comment

Prérequis : Godot 4.7.2 pour Windows (version standard ; utiliser `Godot_v4.7.2-stable_win64_console.exe`
pour voir les messages), le dossier `lumi/` des sources, PC sur secteur, mode d'alimentation
« Performances optimales ». Les résultats s'écrivent dans `%APPDATA%\Lumi\lumi\test\perf\`.

1. **Images/s sur l'Iris Xe** (la mesure la plus attendue), en plein écran 1080p :
   `godot --path . --fullscreen -s res://tools/measure_perf.gd -- --mode=fps --seconds=60`
   (qualité auto, qui doit choisir « moyen »), puis `--uncapped` pour la marge, puis
   `--quality=high`. Refaire une fois sur batterie et une fois `--seconds=1800` pour voir l'effet
   de la chauffe. Objectif : 60 i/s en moyen, 95e centile sous 20 ms.
2. **Démarrage de l'exe** : lancer `Lumi.exe` et lire dans `%APPDATA%\Lumi\lumi\logs\lumi.log`
   la ligne « Lumi est réveillé en … ms » (premier lancement, puis relance) ; chronométrer en plus
   le temps jusqu'à l'image.
3. **Mémoire de l'exe** : Gestionnaire des tâches, colonne Mémoire de `Lumi.exe` après 10 min
   (la mémoire statique de l'outil n'existe pas dans l'exe exporté).
4. **Modèle de langage**, après `tools\setup_llm.ps1` lancé dans le dossier `lumi\` des sources :
   `godot --path . -s res://tools/measure_perf.gd -- --mode=llm --prompts=6` ; mémoire de
   `llama-server.exe` dans le Gestionnaire des tâches. Refaire avec `-Model medium`.
5. **Sauvegarde sur le SSD du PC** : donnée par le mode `fps` (10 `save_all`) ; refaire après une
   journée d'usage réel en copiant `%APPDATA%\Lumi\lumi\lumi.db` sous
   `%APPDATA%\Lumi\lumi\test\perf\vie\lumi.db` puis `--mode=absence --days=0 --db=vie`.
6. **Arrêt brutal sous Windows** (PowerShell, dans `lumi\`) :
   ```
   $m = "$env:TEMP\lumi_marqueur.txt"
   $p = Start-Process godot -PassThru -ArgumentList '--headless','--path','.','-s','res://tools/measure_perf.gd','--','--mode=stress','--db=kill',"--marker=$m"
   Start-Sleep 8; Stop-Process -Id $p.Id -Force
   godot --headless --path . -s res://tools/measure_perf.gd -- --mode=verify --db=kill "--marker=$m"
   ```
   (`Stop-Process -Force` termine le processus comme `kill -9` ; code de sortie 0 = vérification réussie.)
7. **Taille de la base sur la durée** : relever la taille de `lumi.db` chaque semaine pendant un mois.
