# LUMI — Objectifs mesurables : résultats (version 0.1.0)

Mesures du 7 décembre 2026, conteneur Linux (Xeon 4 fils, sans GPU), Godot 4.7.2, tests sans fenêtre
à 60 images/s fixes. Toute la suite passe : `tests/run_tests.sh` → **35 suites réussies, 0 en échec**
(une erreur d'exécution GDScript compte comme un échec). Relancer un objectif :
`tests/run_tests.sh <nom du test>`.

| # | Objectif | Test | Résultat mesuré | Statut |
|---|---|---|---|---|
| M1 | Déplacements réellement 3D, collisions | `test_objectives_motor`, `test_creature` | Dans le vrai monde : pente de 2,37 m sur 4 m gravie (Δy réel 2,19 m) ; bouleau sur le chemin contourné (jamais à moins de 0,32 m de l'axe) et, poussé droit dessus, Lumi est bloqué avec la raison « objet » ; murs du nid : sorties bloquées dans 3 directions sur 8. Saut avec Δy mesuré et montée sur une souche (`test_creature`). | atteint |
| M2 | Autonomie sans aucune entrée | `test_life` | 10 min simulées : 49 choix et 302 réévaluations, **aucune** fenêtre de 5 s sans décision (0/120), **6** types d'options ; 451 m parcourus, 29 objets touchés, 27 concepts formés, 0 erreur de script. | atteint |
| M3 | Apprentissage des effets, généralisation | `test_learning_effects`, `test_life` | Erreur sur de **nouvelles** instances de sortes connues : 0,1061 → 0,0013 (−99 %) ; l'apparence sert (0,0013 contre 0,0318 en ne regardant que le verbe) ; désaccord de l'ensemble 12 fois plus fort sur une sorte jamais vue (incertitude détectée). Dans la vraie boucle : 0,093 → 0,031 entre les deux moitiés de 10 min de vie. | atteint |
| M4 | L'apprentissage change les décisions | `test_mind_decision` | Après un mauvais goût appris, « manger ce concept » choisi 33 fois sur 300, contre 267 sur 300 pour l'aliment bon. | atteint |
| M5 | Compétence motrice apprise | `test_objectives_motor` | Souche de 0,66 m, 36 sauts réels passant par l'esprit (graine 20261207) : **4/10** réussites sur les 10 premiers essais, **8/10** sur les 10 derniers ; écart-type de la politique 0,22 → 0,10. | atteint en exercice dirigé ; dans la vie autonome, Lumi saute encore rarement |
| M6 | Déplacements améliorés par les coûts de sol appris | `test_objectives_motor` | Bande de boue de 6 × 6 m sur la ligne droite, 8 trajets de 13 m : 18,1 s au premier (traversée de la boue), puis 13,2 s (détour) ; vitesses apprises boue 0,50, herbe 1,02 ; moyenne 3 premiers 14,8 s → 3 derniers 13,2 s (−11 %). | atteint (boue placée par le test) |
| M7 | Mémoire après redémarrage | `test_persistence`, `test_life` | Deux processus : le prénom fictif « Camille » appris par le dialogue, sauvegardé, puis réutilisé après relance. Nom « pomme » appris puis retrouvé ; concepts et modèle d'effets identiques après rechargement. Croyances rechargées depuis leur instantané séparé. | atteint |
| M8 | Vie hors ligne cohérente et déterministe | `test_offline_sim` (33 vérifications) | 8 h simulées : horloge +8 h exactement, besoins dans [0, 1] et cohérents (sommeil la nuit, repas aux sources connues), repousse appliquée, épisodes marqués simulés, **état d'apprentissage strictement inchangé**, deux exécutions identiques, plafond 168 h, temps négatif sans effet. Relance après 7 jours d'absence : 2,7 s. | atteint |
| M9 | Émotions agissantes | `test_mind_decision` | Fatigué : part repos/sommeil **1,00** ; curieux : **0,01** ; curiosité et joie font explorer. | atteint |
| M10 | Sauvegarde robuste | `test_db_recovery` (45 vérifications), `tools/measure_perf.gd` | Deux pages écrasées au milieu de la base : restauration depuis la copie, les 1 500 expériences sont là ; en-tête invalide détecté avant SQLite ; ancien journal WAL non rejoué ; base corrompue sans copie : s'ouvre quand même. `kill -9` pendant l'écriture : **10 cycles sur 10** sans perte de ce qui était validé. | atteint (coupure de courant non essayée) |

## Ce que ces résultats ne disent pas

- Les mesures de fluidité, de mémoire et de démarrage n'ont pas été faites sur l'Iris Xe (rendu
  logiciel ici) : voir [performances.md](performances.md), §12, pour la procédure sur le PC cible.
- Aucun modèle de langage n'a tourné : la qualité et la latence des réponses restent à mesurer.
- M5 et M6 sont prouvés dans des situations préparées par le test (souche dédiée, bande de boue) ;
  dans la vie autonome, les sauts restent rares et l'examen/toucher domine les choix (plus de 50 %).
- L'exécutable Windows a été produit et inspecté, mais pas lancé sous Windows.
