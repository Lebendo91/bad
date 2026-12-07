# ADR 0001 — Moteur : Godot 4 (GDScript), rendu « Compatibilité »

- **Statut** : accepté
- **Date** : 2026-12-06

## Contexte
Lumi doit tourner localement sous Windows sur un portable à GPU intégré (Iris Xe, 16 Go), dans un
vrai monde 3D explorable, avec physique, audio, interface et persistance. Le code doit rester
lisible et testable sans éditeur.

## Décision
Godot 4 (4.7), GDScript, moteur physique Jolt, rendu **Compatibilité (OpenGL 3)** par défaut.
Tests unitaires et d'intégration lancés en ligne de commande (`godot --headless -s`).

## Conséquences
- Un seul exécutable exporté, aucun runtime à installer pour l'utilisateur.
- Le rendu Compatibilité est le plus sûr sur Iris Xe ; les effets « illustration » sont faits à la
  main dans les shaders (voir ADR 0002), donc identiques sur les trois moteurs de rendu.
- GDScript est plus lent que du C++ : l'apprentissage reste de petite taille et part sur des fils
  de travail (voir ADR 0005).
- Les scripts lancés avec `-s` ne voient pas les autoloads à la compilation : les tests chargent
  les classes par leur chemin.
