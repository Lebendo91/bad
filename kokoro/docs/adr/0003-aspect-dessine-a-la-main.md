# ADR 0003 — Aspect « dessiné à la main » par un filtre global

- Statut : accepté
- Date : 2026-12-06

## Contexte

La direction artistique demandée est celle d'un petit jeu indépendant japonais dessiné à la
main : contours fins légèrement irréguliers, pastel, grain, parallaxe discrète. La scène est
entièrement vectorielle (Pixi `Graphics`) et ses tracés sont parfaitement réguliers.

## Décision

- Un `DisplacementFilter` est appliqué au conteneur caméra (`style/HandDrawnLook.ts`). Sa carte
  de bruit doux est fixe (générée une fois de façon déterministe), à l'échelle 2,4 : les contours
  ondulent légèrement, de façon identique d'une image à l'autre, donc sans tremblement.
- Un grain de papier (`TilingSprite`) très discret couvre la scène.
- Les fenêtres ont un plan lointain (astres, nuages, collines) qui se décale légèrement avec la
  caméra (parallaxe amortie, bornée à ±50 px).
- Les nouveaux décors (lavis aquarelle, parquet peint, atelier) sont dessinés dans le même esprit.

## Conséquences

- Une seule implémentation pour toute la scène, sans retoucher chaque dessin existant.
- Un filtre plein écran a un coût GPU : **non mesuré**, ni sur ordinateur ni sur mobile (les
  essais ont tourné dans Chromium sans GPU). Le filtre est posé à un seul endroit
  (`HandDrawnLook`) : il peut être retiré ou rendu optionnel sans toucher aux dessins.
- L'échelle du déplacement (2,4 px) est un réglage visuel : plus forte, elle déforme les petits
  détails comme les yeux.

## Alternatives écartées

- Redessiner chaque forme avec des tracés irréguliers : très long, et incohérent avec les objets
  existants.
- Textures peintes (images) : demande des ressources graphiques externes que le projet n'a pas.
