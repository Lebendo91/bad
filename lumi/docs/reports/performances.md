# LUMI — Rapport de performances (version 0.1.0)

Mesures du 7 décembre 2026, faites avec `tools/measure_perf.gd`. **Seuls des chiffres réellement
mesurés figurent ici, chacun avec son contexte.** Les images par seconde ont été mesurées en rendu
**logiciel** (aucun GPU) : elles ne disent rien des performances de l'Iris Xe du PC cible ; ce qui
reste à mesurer là-bas, et comment, est décrit au §10.

## 1. Conditions de mesure

| | |
|---|---|
| Machine | conteneur Linux, Intel Xeon 2,3 GHz, 4 fils, 15 Go de RAM, **sans GPU** |
| Rendu (mesures avec fenêtre) | Xvfb 1280 × 720, Mesa 25.2.8 **llvmpipe** (OpenGL exécuté par le processeur, sur les mêmes 4 fils que le jeu), pilote `opengl3` : même chemin de rendu (Compatibilité) que sur le PC cible |
| Mesures sans fenêtre | `--headless` (aucun rendu) et `--fixed-fps 60` : chaque image vaut 1/60 s de jeu, calculée aussi vite que possible |
| Godot | 4.7.2 compilé depuis les sources, **binaire éditeur** (vérifications de débogage actives : un peu plus lent que l'exe exporté) |
| Code mesuré | commit `4072bf7` ; les mesures des §6 à §8 incluent en plus des retouches en cours de l'esprit (`mind.gd`, `options.gd`, environ 60 lignes) faites en parallèle par un autre chantier |
| Données | bases jetables sous `user://lumi/test/perf/`, sans modèle de langage (`use_llm = false`) |
| Qualité | « auto » détecte llvmpipe et choisit **bas** (échelle de rendu 0,7, 30 i/s au plus) ; mesure refaite en **moyen** (préréglage choisi pour l'Iris Xe) sans limite d'images |
| Charge | aucune autre tâche lourde pendant les mesures (lancées après la fin de la compilation du modèle d'export Windows) |

Commandes (depuis `lumi/`) :

```
X="xvfb-run -a -s '-screen 0 1280x720x24' godot --path . --rendering-driver opengl3 --audio-driver Dummy"
H="godot --headless --path . --audio-driver Dummy --fixed-fps 60"
$X -s res://tools/measure_perf.gd -- --mode=fps --seconds=60                              # §2 à §5
$X -s res://tools/measure_perf.gd -- --mode=fps --seconds=60 --quality=medium --uncapped  # §2 à §5
$H -s res://tools/measure_perf.gd -- --mode=life --minutes=30 --db=vie                    # §6, §7
$X -s res://tools/measure_perf.gd -- --mode=absence --days=0 --db=vie                     # §2, §6
$X -s res://tools/measure_perf.gd -- --mode=absence --days=7 --db=vie                     # §2, §6, §7
$H -s res://tools/measure_perf.gd -- --mode=stress --db=kill --marker=<fichier>  (puis kill -9)
$H -s res://tools/measure_perf.gd -- --mode=verify --db=kill --marker=<fichier>           # §8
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
BOOT_RELANCE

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

RESTE
