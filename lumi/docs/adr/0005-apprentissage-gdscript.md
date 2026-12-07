# ADR 0005 — Apprentissage automatique écrit en GDScript

- **Statut** : accepté
- **Date** : 2026-12-06

## Contexte
L'apprentissage doit être réel et mesurable (effets des actions, renforcement, curiosité,
compétences motrices), tourner sur CPU portable, et ne dépendre d'aucun runtime externe ni
d'aucun téléchargement.

## Décision
De petits modèles écrits en GDScript, testés unitairement :
- `Mlp` (Adam) et `EffectModel` : ensemble de 3 réseaux qui prédit les effets d'un verbe sur un
  objet à partir de son apparence (généralise aux objets jamais vus) ; le désaccord de l'ensemble
  mesure l'incertitude ;
- `LearningProgress` : progrès d'apprentissage par région, base de la curiosité ;
- `QLearner` : Q-learning linéaire SMDP sur les options ;
- `JumpSkill` : politique gaussienne contextuelle améliorée par régression pondérée par la
  récompense ;
- `ConceptLearner` : catégories d'objets apprises et nommées.
L'entraînement long part sur `WorkerThreadPool` ; tout se sérialise (`to_dict`/`from_dict`).

## Conséquences
- Modèles volontairement petits (quelques milliers de paramètres) : apprentissage rapide et
  lisible, mais capacités limitées.
- Les modèles sont sauvegardés avec le reste de la vie de Lumi.
