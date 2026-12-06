# KOKORO — Audit avant la refonte « atelier » (décembre 2026)

Ce document fait l'état des lieux de la version existante avant la refonte demandée
(nouvelle direction artistique, atelier, créations visibles, intentions de l'IA, interface
immersive). Il fixe ce qui est conservé, ce qui change, et pourquoi.

## 1. Ce qui fonctionne (vérifié)

Les vérifications portent sur 85 tests serveur et 10 tests web, exécutés sur une vraie base
PostgreSQL avec pgvector, et sur des parcours manuels dans Chromium.

| Domaine                                                                                | État                                                               |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------------ |
| Comptes, sessions (Argon2id, cookies HttpOnly)                                         | opérationnel                                                       |
| Adoption, œuf, éclosion, apparence et identité générées                                | opérationnel                                                       |
| Simulation paresseuse et déterministe, rattrapage hors ligne, présence                 | opérationnel                                                       |
| Besoins, émotions, personnalité évolutive, passions, habitudes                         | opérationnel                                                       |
| Décisions autonomes (DecisionEngine local, sans appel réseau)                          | opérationnel                                                       |
| 4 pièces, objets, emplacements, inventaire, boutique, cadeaux, décoration              | opérationnel                                                       |
| Conversation en streaming, extraction de souvenirs, résumés (Groq)                     | testé contre un serveur Groq simulé, jamais contre le vrai service |
| Mémoire épisodique, sémantique et personnelle, embeddings locaux, consolidation        | opérationnel                                                       |
| Moments spontanés, notifications in-app, accueil au retour, récompense du jour         | opérationnel                                                       |
| Scène Pixi : 4 pièces vectorielles, personnage chibi, 18 animations, calque accessible | opérationnel (rendu SwiftShader ; 60 fps non mesurés)              |

## 2. Ce qui est incomplet

- L'IA ne peut pas **agir** : elle parle, mais aucune intention structurée n'atteint le
  moteur. Si elle dit « je vais dessiner », rien ne se passe.
- Le contexte de l'IA ne décrit ni sa position précise, ni les objets disponibles, ni les
  actions possibles.
- Les créations ne sont que du **texte** (« J'ai dessiné un chat… ») : aucune image n'existe.
- Il n'y a pas d'atelier, et pas de tenue ni de chapeau de sorcière.
- L'apparence ne se modifie plus après l'éclosion.
- L'interface affiche en permanence des jauges, une barre de six gros boutons et des onglets.
  C'est l'inverse de « discret et immersif ».
- Le rendu est vectoriel, propre et régulier. Il ne ressemble pas à un dessin à la main :
  pas de contours irréguliers, pas de grain de papier, pas de parallaxe.
- Non faits : notifications push (choix documenté), tests e2e Playwright, documentation.

## 3. Structure de la base (conservée)

Il y a 19 tables. La refonte n'en supprime aucune et ne vide aucune donnée.

- `rooms.key` est une chaîne libre : l'atelier s'y ajoute **sans changer le schéma**.
- Deux migrations, **additives** :
  - la table `artworks` (créations), avec une contrainte unique (personnage, début du dessin) qui
    garantit une seule œuvre par dessin ;
  - une colonne **facultative** `messages.artworkId`, pour qu'une bulle « Regarde ce que j'ai
    fait ! » montre l'œuvre. Les messages existants gardent `NULL` : aucune donnée n'est réécrite.
- `characters.appearance` est du JSON. Le nouveau champ `outfitStyle` est **facultatif** ; son
  absence vaut `dress`, ce qui garde les personnages existants intacts.

## 4. Décisions de la refonte

1. **L'atelier est une 5e pièce**, la pièce principale (`order: -1`, à gauche de la chambre).
   Les autres pièces gardent leur ordre, donc les trajets existants ne changent pas. Pour les
   mondes existants, l'atelier est ajouté au chargement du personnage, une seule fois. Cet ajout
   est idempotent et protégé par la contrainte unique `(worldId, key)`, et il ne supprime rien.
2. **La petite sorcière** devient le look de départ des nouveaux personnages : cheveux bleus,
   tenue violette, chapeau. Le style garde une part de hasard (coiffure, nuances). Les
   personnages existants **ne sont pas modifiés** : un panneau de personnalisation permet à
   l'utilisateur de choisir ce look s'il le souhaite.
3. **Des créations réelles.** Une activité « dessiner » menée à son terme crée une ligne
   `artworks` (sujet, graine). Le sujet et la graine sont une fonction pure de la graine du
   personnage et du début de l'activité. La toile se remplit donc pendant le dessin, et le même
   dessin est enregistré à la fin. L'image est produite par `drawArtwork(sujet, graine)`,
   partagée entre le client et la galerie. Une activité interrompue ne produit **rien**.
4. **Le cerveau IA reste Groq.** L'IA reçoit sa position, son état, ses besoins, les objets
   et les actions possibles. Dans une conversation, elle peut émettre **une** intention
   structurée (`<act:activité[:objet]>`). Le moteur la valide (objet existant, personnage
   éveillé, activité possible) et l'exécute par la même voie que les décisions de la
   simulation. La réponse ne dit jamais qu'une action est faite : elle dit qu'elle va la faire.
5. **La vie ordinaire reste locale** (DecisionEngine, sans appel réseau). Groq ne sert qu'à la
   conversation, aux réactions (cadeau, retour), à l'extraction de souvenirs et aux résumés.
   Il n'y a pas d'appel permanent.
6. **Une narration discrète.** Un journal de vie est construit à partir des faits de la
   simulation (activités, créations, découvertes, passions). La dernière ligne s'affiche en
   petit sous la scène, et le journal complet est accessible.
7. **L'interface est centrée sur le monde.**
   - Les jauges et les étoiles sortent de l'écran principal et passent dans le profil et la
     boutique.
   - Un petit dock d'icônes remplace la barre d'actions.
   - On change de pièce par les portes, sur les bords de la scène.
8. **Une direction artistique « dessinée à la main ».** Le moteur Pixi est conservé, avec ses
   contrats, son accessibilité et ses tests. Son style change :
   - traits fins légèrement irréguliers et déterministes, grain de papier, ombres douces ;
   - palette pastel, parallaxe discrète ;
   - tenue et chapeau de sorcière, atelier dessiné, animation « observer » ;
   - toile du chevalet qui se remplit, corde à dessins.

## 5. Ce qui n'est pas remplacé

Le moteur de simulation, les moteurs IA (Groq, mémoire, émotions, personnalité, décisions),
le schéma de base, l'API et les écrans fonctionnels (chat, cadeaux, boutique, souvenirs,
réglages, notifications) sont adaptés, pas réécrits.

## 6. Bilan après la refonte (6 décembre 2026)

### Vérifié

- Tests automatisés : 111 tests serveur sur une vraie base PostgreSQL avec pgvector,
  10 tests du paquet partagé, 10 tests web. Types et lint propres.
- Tests de bout en bout Playwright, 8 sur 8, sur ordinateur (1280 × 720) et sur mobile émulé
  (Pixel 7). Ils couvrent :
  - l'écran principal discret, avec les jauges dans le profil ;
  - le journal, la galerie et la personnalisation ;
  - le changement de pièce par les portes et les flèches ;
  - les fonctions existantes sans IA : conversation, câlin, cadeau, proposition d'activité,
    boutique.
- Intentions de l'IA, de bout en bout contre le faux serveur Groq :
  - une action possible est lancée et enregistrée ;
  - une action impossible n'est pas lancée, et la réponse le dit ;
  - une balise inconnue est ignorée.
- Ajout de l'atelier à un monde existant : une seule fois, même avec deux chargements
  simultanés, sans toucher aux autres pièces ni aux objets.
- Une semaine de vie simulée : l'atelier est réellement utilisé (31 à 44 dessins, 38 à 48
  observations selon le personnage).
- Dans l'application réelle (Chromium) :
  - la toile du chevalet se remplit pendant le dessin, à côté du personnage, avec le bras levé ;
  - un changement d'apparence s'applique tout de suite.

### Non vérifié

- La conversation et les intentions avec le **vrai** modèle Groq : aucune clé n'est disponible
  dans cet environnement. Le respect du format `<act:…>` par le modèle réel reste à observer.
- La fluidité (60 images par seconde) et le coût du filtre « dessiné à la main » sur un vrai
  téléphone ou un GPU réel. Les essais ont tourné dans Chromium avec un rendu logiciel.
- Les appareils tactiles réels : seule l'émulation mobile de Playwright a été utilisée.
- La migration sur une base de production existante. Elle a été jouée sur les bases de
  développement et de test.

### Limites connues

- Le pinceau est petit et peu visible pendant le geste de peinture.
- Le journal est recalculé à chaque lecture, sans cache. Les pages sont limitées à
  100 entrées.
