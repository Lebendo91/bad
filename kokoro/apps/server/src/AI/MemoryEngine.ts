import { randomUUID } from 'node:crypto';
import { ACTIVITIES, type ActivityKind, type MemoryType, type MemoryView } from '@kokoro/shared';
import type { Db } from '../db.ts';
import type { Memory, Prisma } from '../generated/prisma/client.ts';
import { type Pronoun, resolveInclusive } from '../lib/grammar.ts';
import { clamp01 } from '../lib/rng.ts';
import { type EmbeddingProvider, keywords, toPgVector } from './EmbeddingProvider.ts';

/**
 * Mémoire à plusieurs niveaux :
 * - immédiate : les derniers messages de la conversation (gérée par ConversationEngine, non stockée ici) ;
 * - épisodique : ce qui s'est passé (activités, cadeaux, conversations marquantes) ;
 * - sémantique : ce que le personnage sait (faits sur l'utilisateur, préférences, opinions) ;
 * - personnelle : ce qui le construit (passions, étapes de la relation, rêves).
 *
 * Le rappel ne renvoie qu'une poignée de souvenirs pertinents : jamais toute la mémoire.
 */

export type Tx = Prisma.TransactionClient;

export interface NewMemory {
  type: MemoryType;
  kind: string;
  content: string;
  importance: number;
  valence?: number;
  tags?: string[];
  occurredAt: Date;
  pinned?: boolean;
  /** Si fourni, un souvenir existant avec la même clé est renforcé et mis à jour au lieu d'être dupliqué. */
  dedupeKey?: string;
}

export interface RecalledMemory {
  memory: Memory;
  similarity: number;
  score: number;
}

const MAX_CONTENT = 400;
const CANDIDATES = 30;

export function toMemoryView(m: Memory): MemoryView {
  return {
    id: m.id,
    type: m.type as MemoryType,
    kind: m.kind,
    content: m.content,
    importance: m.importance,
    occurredAt: m.occurredAt.toISOString(),
    pinned: m.pinned,
  };
}

const DAY = 86_400_000;
/** Nombre de souvenirs d'une même activité au-delà duquel ils sont résumés en une habitude. */
const HABIT_THRESHOLD = 4;

export interface ConsolidationReport {
  decayed: number;
  archived: number;
  habits: number;
}

export class MemoryEngine {
  constructor(
    private readonly db: Db,
    private readonly embeddings: EmbeddingProvider,
  ) {}

  /** Enregistre un souvenir (avec son vecteur) ; idempotent pour une même `dedupeKey`. */
  async store(characterId: string, input: NewMemory, tx: Tx = this.db): Promise<Memory> {
    const content = input.content.trim().slice(0, MAX_CONTENT);
    const importance = clamp01(input.importance);
    if (input.dedupeKey) {
      const existing = await tx.memory.findFirst({ where: { characterId, dedupeKey: input.dedupeKey, archived: false } });
      if (existing) {
        const updated = await tx.memory.update({
          where: { id: existing.id },
          data: {
            content,
            importance: Math.max(existing.importance, importance),
            occurredAt: input.occurredAt,
            strength: Math.min(2, existing.strength + 0.3),
          },
        });
        if (existing.content !== content) await this.writeEmbedding(tx, updated.id, content);
        return updated;
      }
    }
    const memory = await tx.memory.create({
      data: {
        id: randomUUID(),
        characterId,
        type: input.type,
        kind: input.kind,
        content,
        importance,
        valence: input.valence ?? 0,
        tags: input.tags ?? [],
        occurredAt: input.occurredAt,
        pinned: input.pinned ?? false,
        dedupeKey: input.dedupeKey ?? null,
      },
    });
    await this.writeEmbedding(tx, memory.id, content);
    return memory;
  }

  private async writeEmbedding(tx: Tx, memoryId: string, content: string): Promise<void> {
    const vector = toPgVector(await this.embeddings.embed(content));
    await tx.$executeRaw`
      INSERT INTO "memory_embeddings" ("memoryId", "model", "vector")
      VALUES (${memoryId}, ${this.embeddings.model}, ${vector}::vector)
      ON CONFLICT ("memoryId") DO UPDATE SET "model" = EXCLUDED."model", "vector" = EXCLUDED."vector"`;
  }

  /**
   * Rappel contextuel : présélection par similarité vectorielle (index HNSW), puis score final
   * combinant pertinence, importance, récence, force du souvenir et épinglage.
   * Les souvenirs rappelés sont renforcés (comme un vrai rappel).
   */
  async recall(
    characterId: string,
    query: string,
    options: { limit?: number; now: Date; types?: MemoryType[]; reinforce?: boolean },
  ): Promise<RecalledMemory[]> {
    const limit = options.limit ?? 6;
    const types = options.types ?? ['episodic', 'semantic', 'personal'];
    const vector = toPgVector(await this.embeddings.embed(query));
    const rows = await this.db.$queryRaw<{ id: string; similarity: number }[]>`
      SELECT m."id", 1 - (e."vector" <=> ${vector}::vector) AS similarity
      FROM "memories" m
      JOIN "memory_embeddings" e ON e."memoryId" = m."id"
      WHERE m."characterId" = ${characterId} AND m."archived" = false AND m."type" = ANY(${types})
      ORDER BY e."vector" <=> ${vector}::vector
      LIMIT ${CANDIDATES}`;
    if (rows.length === 0) return [];
    const memories = await this.db.memory.findMany({ where: { id: { in: rows.map((r) => r.id) } } });
    const byId = new Map(memories.map((m) => [m.id, m]));
    const queryWords = new Set(keywords(query));
    const scored: RecalledMemory[] = [];
    for (const row of rows) {
      const memory = byId.get(row.id);
      if (!memory) continue;
      const similarity = Number(row.similarity);
      const ageDays = Math.max(0, (options.now.getTime() - memory.occurredAt.getTime()) / 86_400_000);
      const recency = Math.exp(-ageDays / 14);
      const tagHit = memory.tags.some((t) => queryWords.has(t)) ? 0.1 : 0;
      const score = 0.5 * similarity + 0.2 * memory.importance + 0.12 * recency + 0.08 * Math.min(1, memory.strength / 2) + (memory.pinned ? 0.1 : 0) + tagHit;
      // Un souvenir sans aucun lien avec la question n'est retenu que s'il est très important.
      if (similarity < 0.08 && memory.importance < 0.8 && !memory.pinned) continue;
      scored.push({ memory, similarity, score });
    }
    scored.sort((a, b) => b.score - a.score);
    const selected = scored.slice(0, limit);
    if (options.reinforce !== false && selected.length > 0) {
      await this.db.memory.updateMany({
        where: { id: { in: selected.map((s) => s.memory.id) } },
        data: { lastAccessedAt: options.now, accessCount: { increment: 1 }, strength: { increment: 0.1 } },
      });
    }
    return selected;
  }

  /** Faits essentiels (prénom de l'utilisateur, préférences fortes) : toujours utiles au contexte. */
  async coreFacts(characterId: string, limit = 5): Promise<Memory[]> {
    return this.db.memory.findMany({
      where: { characterId, archived: false, type: 'semantic', kind: { in: ['user_fact', 'preference'] } },
      orderBy: [{ pinned: 'desc' }, { importance: 'desc' }, { occurredAt: 'desc' }],
      take: limit,
    });
  }

  async list(characterId: string, options: { type?: MemoryType; limit?: number; before?: Date } = {}): Promise<Memory[]> {
    return this.db.memory.findMany({
      where: {
        characterId,
        archived: false,
        ...(options.type ? { type: options.type } : {}),
        ...(options.before ? { occurredAt: { lt: options.before } } : {}),
      },
      orderBy: { occurredAt: 'desc' },
      take: Math.min(100, options.limit ?? 40),
    });
  }

  async setPinned(characterId: string, memoryId: string, pinned: boolean): Promise<boolean> {
    const { count } = await this.db.memory.updateMany({ where: { id: memoryId, characterId }, data: { pinned } });
    return count > 0;
  }

  /**
   * Consolidation (comme pendant le sommeil) : les souvenirs anodins s'estompent, les plus faibles
   * sont archivés, et les activités répétées deviennent une habitude résumée en un seul souvenir.
   * Rien n'est supprimé ; les souvenirs épinglés ne sont jamais touchés.
   */
  async consolidate(characterId: string, now: number, since: number | null, pronoun: Pronoun): Promise<ConsolidationReport> {
    return this.db.$transaction(async (tx) => {
      const days = since === null ? 1 : Math.min(30, Math.max(0, (now - since) / DAY));
      // Érosion proportionnelle au temps écoulé ; les souvenirs importants résistent mieux.
      const decayed = await tx.$executeRaw`
        UPDATE "memories" SET "strength" = GREATEST(0.05, "strength" * POWER(0.86 + 0.12 * "importance", ${days}))
        WHERE "characterId" = ${characterId} AND "type" = 'episodic' AND "pinned" = false AND "archived" = false
          AND COALESCE("lastAccessedAt", "occurredAt") < ${new Date(now - 3 * DAY)}`;

      const { count: archived } = await tx.memory.updateMany({
        where: {
          characterId,
          type: 'episodic',
          pinned: false,
          archived: false,
          importance: { lt: 0.35 },
          strength: { lt: 0.25 },
          occurredAt: { lt: new Date(now - 14 * DAY) },
        },
        data: { archived: true },
      });

      const old = await tx.memory.findMany({
        where: { characterId, type: 'episodic', kind: 'activity', pinned: false, archived: false, occurredAt: { lt: new Date(now - 7 * DAY) } },
        orderBy: { occurredAt: 'asc' },
      });
      const groups = new Map<string, Memory[]>();
      for (const m of old) {
        const kind = m.tags[0];
        if (kind && kind in ACTIVITIES) groups.set(kind, [...(groups.get(kind) ?? []), m]);
      }
      let habits = 0;
      for (const [kind, group] of groups) {
        if (group.length < HABIT_THRESHOLD) continue;
        // On garde le souvenir le plus marquant comme exemple vivant ; les autres rejoignent le résumé.
        const keep = group.reduce((best, m) => (m.importance > best.importance ? m : best));
        const absorbed = group.filter((m) => m.id !== keep.id);
        const label = resolveInclusive(ACTIVITIES[kind as ActivityKind].pastLabel, pronoun);
        const dedupeKey = `habit:${kind}`;
        const summary =
          (await tx.memory.findFirst({ where: { characterId, dedupeKey, archived: false } })) ??
          (await this.store(
            characterId,
            { type: 'personal', kind: 'habit', content: label, importance: 0.5, tags: ['habitude', kind], occurredAt: new Date(now), dedupeKey },
            tx,
          ));
        await tx.memory.updateMany({ where: { id: { in: absorbed.map((m) => m.id) } }, data: { archived: true, consolidatedIntoId: summary.id } });
        // Le souvenir gardé en exemple compte aussi.
        const total = (await tx.memory.count({ where: { consolidatedIntoId: summary.id } })) + 1;
        const content = `${capitalize(label)} ${total} fois ces derniers temps : c'est devenu une habitude.`;
        await this.store(
          characterId,
          {
            type: 'personal',
            kind: 'habit',
            content,
            importance: Math.min(0.7, 0.4 + total * 0.02),
            tags: ['habitude', kind],
            occurredAt: new Date(now),
            dedupeKey,
          },
          tx,
        );
        habits++;
      }
      return { decayed, archived, habits };
    });
  }

  /** « Oublier » à la demande de l'utilisateur : archivage, pas de suppression physique. */
  async forget(characterId: string, memoryId: string): Promise<boolean> {
    const { count } = await this.db.memory.updateMany({ where: { id: memoryId, characterId }, data: { archived: true, pinned: false } });
    return count > 0;
  }
}

const capitalize = (s: string): string => (s.length > 0 ? s[0]?.toUpperCase() + s.slice(1) : s);
