# ADR 0004 — Persistance SQLite (godot-sqlite), transactions et copies de secours

- **Statut** : accepté
- **Date** : 2026-12-06

## Contexte
La vie de Lumi doit survivre aux fermetures, aux plantages et aux coupures. Les mémoires
(épisodique, sémantique, procédurale, sociale, journal) sont structurées et interrogées.

## Décision
- SQLite via l'extension GDExtension godot-sqlite (bibliothèques Windows et Linux embarquées).
- Mode WAL, tables STRICT, écritures mises en file et validées en **une transaction** toutes les
  5 s ; vérification d'intégrité au démarrage.
- Copies `VACUUM INTO` dans `user://lumi/backups/` (5 récentes + 1 par jour sur 7 jours),
  restauration automatique si l'en-tête ou l'intégrité est mauvais.

## Conséquences
- Une fermeture brutale perd au plus quelques secondes de vie, jamais la base.
- Les fichiers restent dans le dossier de données de l'application.
