# ADR 0007 — Confinement de Lumi à son monde virtuel

- **Statut** : accepté
- **Date** : 2026-12-06

## Contexte
Le cahier des charges impose : aucun accès libre aux fichiers personnels, aucune commande
système, aucune modification de Windows, aucun accès réseau non autorisé, aucune installation ni
téléchargement autonome ; l'apprentissage ne doit jamais permettre de contourner ces limites.

## Décision
- L'esprit n'agit que par les **verbes du monde** (aller, regarder, toucher, pousser, sauter,
  manger…). Aucun verbe ne touche au système ; l'apprentissage ne fait que pondérer ces verbes.
- Fichiers : uniquement `user://lumi/` (base, copies, journaux, réglages).
- Réseau : uniquement `127.0.0.1` vers le serveur d'inférence local ; toute autre adresse est
  refusée par le client.
- Le seul processus lancé est `llama-server`, chemin fixé par l'utilisateur dans les réglages,
  arguments construits par le code (jamais par le modèle).
- Les sorties du modèle de langage sont du texte affiché, jamais exécuté ni interprété.

## Conséquences
- Lumi peut expérimenter librement dans son monde sans risque pour la machine.
- Ajouter une capacité « système » exigerait une décision explicite et un nouvel ADR.
