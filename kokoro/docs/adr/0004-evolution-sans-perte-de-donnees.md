# ADR 0004 — Faire évoluer les mondes existants sans perte de données

- Statut : accepté
- Date : 2026-12-06

## Contexte

La refonte ajoute une pièce (l'atelier), des œuvres, une tenue de sorcière et un journal de vie.
Consigne : ne pas réinitialiser la base, ne supprimer ni souvenirs ni conversations, et assurer
la compatibilité de tout remplacement technique.

## Décision

- **Deux migrations, uniquement additives** (`apps/server/prisma/migrations/`) :
  - `20261206000000_artworks` : nouvelle table `artworks` ;
  - `20261206010000_message_artwork` : colonne facultative `messages.artworkId`
    (`ON DELETE SET NULL` : supprimer une œuvre n'efface jamais un message).
    Aucune table ni colonne existante n'est supprimée ou renommée ; aucune donnée n'est réécrite.
- **L'atelier est ajouté au chargement** d'un monde qui ne l'a pas (`CharacterStore.addMissingRooms`),
  une seule fois, avec ses meubles de départ. Rien n'est déplacé ni effacé. La contrainte unique
  `(worldId, key)` empêche un doublon si deux requêtes chargent le monde en même temps.
- **Apparence** : `outfitStyle` est un champ facultatif du JSON d'apparence. Un personnage créé
  avant la refonte n'en a pas et garde sa robe (`dress`) ; seuls les nouveaux personnages
  naissent en petite sorcière. L'utilisateur peut changer la tenue à tout moment.
- **Journal de vie** : calculé à la lecture à partir de l'historique existant (activités,
  souvenirs, événements, œuvres). Aucune table nouvelle, et il couvre aussi la vie passée.

## Conséquences

- Un `prisma migrate deploy` suffit pour passer une base existante à la nouvelle version.
- Le journal coûte quelques requêtes à chaque lecture (paginées, 100 entrées au plus).
- Vérifié par les tests serveur (monde existant sans atelier, ajout idempotent) ; la migration
  n'a pas été jouée sur une base de production réelle.
