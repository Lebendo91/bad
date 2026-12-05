-- Objets rangés : un objet peut ne pas occuper d'emplacement visible.
-- L'index unique (roomId, slotId) reste valable : PostgreSQL considère les NULL comme distincts.
ALTER TABLE "world_objects" ALTER COLUMN "slotId" DROP NOT NULL;
