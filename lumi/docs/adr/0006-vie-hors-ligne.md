# ADR 0006 — Vie hors ligne simulée de façon déterministe, sans apprentissage

- **Statut** : accepté
- **Date** : 2026-12-06

## Contexte
Le temps de Lumi suit l'heure réelle. Quand l'application est fermée, le monde et Lumi doivent
avoir « vécu », sans mentir sur ce qui s'est passé.

## Décision
- Au démarrage, le temps écoulé est calculé (borné à 7 jours, protégé contre les retours en
  arrière de l'horloge système).
- Une simulation légère et **déterministe** (graine tirée de la sauvegarde) fait évoluer besoins,
  sommeil, repas pris à des sources connues, repousse du monde et émotions.
- Les épisodes produits sont marqués **simulés** ; **aucun apprentissage** n'a lieu hors ligne,
  puisque Lumi n'a rien réellement expérimenté.

## Conséquences
- Au retour, Lumi peut raconter son absence de façon cohérente, en la présentant comme un
  résumé et non comme des souvenirs vécus.
