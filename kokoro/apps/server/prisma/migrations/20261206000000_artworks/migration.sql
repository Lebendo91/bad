-- Créations du personnage. Migration additive : aucune table existante n'est modifiée.
CREATE TABLE "artworks" (
    "id" TEXT NOT NULL,
    "characterId" TEXT NOT NULL,
    "subject" TEXT NOT NULL,
    "seed" INTEGER NOT NULL,
    "title" TEXT NOT NULL,
    "itemId" TEXT,
    "startedAt" TIMESTAMP(3) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "artworks_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "artworks_characterId_startedAt_key" ON "artworks"("characterId", "startedAt");
CREATE INDEX "artworks_characterId_createdAt_idx" ON "artworks"("characterId", "createdAt");

ALTER TABLE "artworks" ADD CONSTRAINT "artworks_characterId_fkey" FOREIGN KEY ("characterId") REFERENCES "characters"("id") ON DELETE CASCADE ON UPDATE CASCADE;
