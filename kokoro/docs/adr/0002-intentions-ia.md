# ADR 0002 — Intentions de l'IA validées et exécutées par la simulation

- Statut : accepté
- Date : 2026-12-06

## Contexte

Avant la refonte, l'IA parlait mais ne pouvait pas agir : si elle disait « je vais dessiner »,
rien ne se passait. La demande : l'IA connaît la position, les besoins, les objets et les actions
possibles, et transmet des intentions structurées, sans appels API permanents. Aucune action ne
doit être présentée comme faite si elle ne l'a pas été.

## Décision

- Le contexte envoyé au modèle (`ContextBuilder`) décrit la pièce, les objets proches et la
  liste des actions **réellement faisables** à cet instant (`possibleActions`), sous forme de
  balises `<act:activité[:objet]>`. Les règles demandent au modèle de ne jamais dire qu'une
  action est faite.
- Le modèle peut terminer sa réponse par une seule balise. Le filtre de flux la retire du texte
  diffusé, même coupée entre deux morceaux, et la retient.
- Après la réponse, `applyIntent` revérifie la faisabilité avec les mêmes règles que le moteur de
  décision (heure, phase de la journée, fatigue, objets utilisables, sommeil). L'intention n'est
  exécutée que si elle est possible : même chemin que la vie autonome (`interrupt`).
- `ChatTurnView.action` indique `{ kind, itemId, executed }`. L'interface raconte ce qui a été
  lancé (« Mochi part dessiner (chevalet) ») ou dit que ce n'était pas possible.
- La vie ordinaire reste entièrement locale : l'IA n'est sollicitée que lorsque l'utilisateur
  parle (ou pour une réaction ponctuelle), jamais en tâche de fond pour décider.

## Conséquences

- La sortie du modèle n'est jamais exécutée directement : une balise inconnue ou impossible est
  ignorée (journalisée), sans effet sur la simulation.
- La liste d'actions coûte des tokens : elle est plafonnée à 28 entrées, les plus proches
  d'abord, et le budget du contexte est passé de 3 200 à 3 600 tokens estimés.
- Le comportement face au vrai modèle Groq n'a pas pu être vérifié (pas de clé dans cet
  environnement) : il est testé contre un faux serveur Groq local.

## Alternatives écartées

- Appel d'outils natif (function calling) : plus verbeux pour une seule action par réplique, et
  moins tolérant au streaming de texte.
- Laisser l'IA piloter la vie autonome : coûteux en appels et contraire à la demande.
