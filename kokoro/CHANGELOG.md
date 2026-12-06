# Changelog

Format inspiré de [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/).

## [Non publié] — Refonte « atelier »

### Ajouté

- **Atelier** : cinquième pièce, avec chevalet, table, corde à dessins, étagère, pots et vase.
  Il est ajouté une seule fois aux mondes existants, sans rien déplacer ni effacer.
- **Créations visibles** : un dessin mené à son terme produit une œuvre. La toile du chevalet se
  remplit pendant le dessin, les dernières œuvres pendent à la corde, et la galerie les montre
  toutes.
- **Petite sorcière** : tenue et chapeau de sorcière, blouse de peintre. Nouveau look par défaut
  des personnages qui naissent ; les personnages existants gardent le leur.
- **Personnalisation** de l'apparence à tout moment (tenue, accessoire, coiffure, couleurs),
  appliquée tout de suite dans la scène.
- **Journal de vie** : ce qui s'est réellement passé, jour par jour (activités notables, œuvres,
  découvertes, passions, cadeaux). La dernière ligne s'affiche brièvement sous l'en-tête.
- **Intentions de l'IA** : en conversation, le personnage peut décider d'une action (« je vais
  peindre »). Le serveur vérifie qu'elle est possible avant de la lancer, et l'interface dit si
  elle a été lancée ou non.
- Activité « observer », et geste de peinture au chevalet.
- Navigation par les portes de la scène et par de petites flèches.
- Tests de bout en bout Playwright (ordinateur et mobile).

### Modifié

- Écran principal centré sur le monde : les jauges et les étoiles passent dans le profil, la
  barre d'actions devient un petit dock d'icônes, et les panneaux s'ouvrent depuis un menu.
- Aspect « dessiné à la main » : contours légèrement irréguliers, grain de papier, parallaxe
  des fenêtres.
- Le contexte de l'IA décrit la pièce, les objets proches et les actions possibles.
- Les bulles et la conversation peuvent montrer une œuvre.

### Corrigé

- Le contexte de l'IA décrivait l'activité en cours avec une faute de conjugaison
  (« Tu vient… »).
- Le menu principal s'ouvrait sous la ligne de narration.
- Pagination du journal : deux faits survenus au même instant ne peuvent plus être séparés
  entre deux pages (l'un des deux était perdu).

### Base de données

- Deux migrations additives : table `artworks` et colonne facultative `messages.artworkId`.
  Aucune donnée existante n'est modifiée (voir l'ADR 0004).
