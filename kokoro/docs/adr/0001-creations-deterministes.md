# ADR 0001 — Créations décrites par un sujet et une graine, sans image stockée

- Statut : accepté
- Date : 2026-12-06

## Contexte

La refonte demande que les dessins du personnage soient réellement visibles : sur le chevalet
pendant qu'il dessine, sur la corde à dessins de l'atelier, dans une galerie et dans ses bulles.
Avant la refonte, un dessin n'était qu'une phrase (« J'ai dessiné un chat »).

## Décision

- Une création est entièrement déterminée par `(sujet, graine)`. `creationFor(seedDuPersonnage,
  débutDuDessin)` (fonction pure, `packages/shared/src/artwork.ts`) les choisit au début du
  dessin. `drawArtwork(sujet, graine)` produit des chemins SVG dans un cadre de 160 × 120, dans
  l'ordre où le personnage les trace.
- Le serveur n'enregistre que `subject`, `seed` (entier signé 32 bits), `title`, `itemId` et
  `startedAt` dans la table `artworks`. La contrainte unique `(characterId, startedAt)` garantit
  une seule œuvre par dessin, même si la simulation est rejouée ou synchronisée deux fois.
- Le client redessine l'œuvre : en Pixi (chevalet, corde) et en SVG (galerie, bulles, journal).
  Pendant un dessin, le chevalet montre les `n` premières formes, `n` étant proportionnel à
  l'avancement.
- Seul un dessin mené à son terme produit une œuvre ; un dessin interrompu ne produit rien.

## Conséquences

- Aucune image à stocker, servir ni modérer ; aucun service de génération d'image payant.
- Le même dessin s'affiche partout, identique au pixel près, et la toile en cours est cohérente
  avec l'œuvre finale.
- Changer `drawArtwork` change l'apparence des œuvres déjà enregistrées. Toute évolution du
  dessinateur doit donc rester compatible (nouveaux sujets plutôt que modification des anciens).

## Alternatives écartées

- Génération d'images par une API : coût, latence, dépendance réseau, et contraire à la consigne
  « pas de service payant sans validation ».
- Stocker un SVG par œuvre : plus lourd, et sans bénéfice tant que le dessin est déterministe.
