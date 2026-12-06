-- Un message du personnage peut montrer une création. Colonne facultative : les messages
-- existants ne changent pas (artworkId reste NULL).
ALTER TABLE "messages" ADD COLUMN "artworkId" TEXT;

ALTER TABLE "messages" ADD CONSTRAINT "messages_artworkId_fkey" FOREIGN KEY ("artworkId") REFERENCES "artworks"("id") ON DELETE SET NULL ON UPDATE CASCADE;
