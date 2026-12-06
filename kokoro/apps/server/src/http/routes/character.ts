import {
  ACCENT_COLORS,
  ACCESSORIES,
  ACTIVITIES,
  type ActivityKind,
  DAY_PHASES,
  EYE_COLORS,
  HAIR_COLORS,
  HAIR_STYLES,
  type HabitView,
  OUTFIT_COLORS,
  OUTFIT_STYLES,
  type ProfileView,
  SKIN_TONES,
  TRAIT_KEYS,
  type TraitKey,
} from '@kokoro/shared';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { toMemoryView } from '../../AI/MemoryEngine.ts';
import { describeTemperament, traitAdjective } from '../../AI/PersonalityEngine.ts';
import type { AppContext } from '../../context.ts';
import { resolveInclusive } from '../../lib/grammar.ts';
import { relationshipView } from '../../services/views.ts';
import { HttpError, parse } from '../errors.ts';
import { requireUser } from '../session.ts';

const HatchBody = z.object({ name: z.string().max(40), pronoun: z.enum(['il', 'elle', 'iel']).optional() }).strict();
const MemoriesQuery = z.object({
  type: z.enum(['episodic', 'semantic', 'personal']).optional(),
  before: z.iso.datetime().optional(),
  limit: z.coerce.number().int().min(1).max(100).optional(),
});
const PinBody = z.object({ pinned: z.boolean() }).strict();

/** Une valeur du catalogue, et rien d'autre (pas de couleur arbitraire). */
const among = <T extends string>(values: readonly T[]) =>
  z.string().refine((v): v is T => (values as readonly string[]).includes(v), 'valeur hors catalogue') as unknown as z.ZodType<T>;
const AppearanceBody = z
  .object({
    hairStyle: among(HAIR_STYLES).optional(),
    hairColor: among(HAIR_COLORS).optional(),
    eyeColor: among(EYE_COLORS).optional(),
    skinTone: among(SKIN_TONES).optional(),
    outfitColor: among(OUTFIT_COLORS).optional(),
    accentColor: among(ACCENT_COLORS).optional(),
    accessory: among(ACCESSORIES).optional(),
    outfitStyle: among(OUTFIT_STYLES).optional(),
  })
  .strict()
  .refine((body) => Object.keys(body).length > 0, 'rien à modifier');

export async function characterRoutes(app: FastifyInstance, ctx: AppContext): Promise<void> {
  const { characters } = ctx;

  app.get('/api/character', async (request) => {
    const user = requireUser(request);
    return { character: await characters.view(user.id) };
  });

  app.post('/api/character/adopt', async (request, reply) => {
    const user = requireUser(request);
    await characters.adopt(user);
    return reply.status(201).send({ character: await characters.view(user.id) });
  });

  app.post('/api/character/hatch', async (request) => {
    const user = requireUser(request);
    const body = parse(HatchBody, request.body);
    return { character: await characters.hatch(user, body) };
  });

  app.patch('/api/character/appearance', async (request) => {
    const user = requireUser(request);
    const body = parse(AppearanceBody, request.body);
    return { character: await characters.updateAppearance(user.id, body) };
  });

  app.get('/api/character/profile', async (request): Promise<{ profile: ProfileView }> => {
    const user = requireUser(request);
    const id = await characters.requireIdForUser(user.id);
    const loaded = await characters.sync(id);
    const { state, character } = loaded;
    const [memories, activitiesDone] = await Promise.all([
      ctx.db.memory.count({ where: { characterId: id, archived: false } }),
      ctx.db.activity.count({ where: { characterId: id, status: 'done' } }),
    ]);
    const traitLabels = Object.fromEntries(TRAIT_KEYS.map((k) => [k, traitAdjective(k, state.traits[k], state.pronoun)])) as Record<TraitKey, string>;
    const habits: HabitView[] = [];
    for (const [kind, counts] of Object.entries(state.habits) as [ActivityKind, number[]][]) {
      if (kind === 'idle' || kind === 'greet_user') continue;
      counts.forEach((count, i) => {
        const phase = DAY_PHASES[i];
        if (phase && count >= 3) habits.push({ kind, label: resolveInclusive(ACTIVITIES[kind].label, state.pronoun), phase, count: Math.round(count) });
      });
    }
    habits.sort((a, b) => b.count - a.count);
    const rel = relationshipView(character.relationship, ctx.clock.now());
    return {
      profile: {
        temperament: describeTemperament(state.traits, state.pronoun),
        traitLabels,
        passions: state.flags.passions,
        habits: habits.slice(0, 6),
        stats: {
          daysTogether: rel.daysTogether,
          totalMessages: character.relationship?.totalMessages ?? 0,
          giftsReceived: character.relationship?.giftsReceived ?? 0,
          memories,
          activitiesDone,
          bornAt: character.bornAt?.toISOString() ?? null,
        },
      },
    };
  });

  app.get('/api/character/memories', async (request) => {
    const user = requireUser(request);
    const query = parse(MemoriesQuery, request.query);
    const id = await characters.requireIdForUser(user.id);
    const list = await ctx.memory.list(id, { type: query.type, limit: query.limit, before: query.before ? new Date(query.before) : undefined });
    return { memories: list.map(toMemoryView) };
  });

  app.patch('/api/character/memories/:memoryId', async (request) => {
    const user = requireUser(request);
    const { memoryId } = parse(z.object({ memoryId: z.string().min(1).max(64) }), request.params);
    const body = parse(PinBody, request.body);
    const id = await characters.requireIdForUser(user.id);
    if (!(await ctx.memory.setPinned(id, memoryId, body.pinned))) throw new HttpError(404, 'not_found', 'Souvenir introuvable.');
    return { ok: true };
  });

  app.delete('/api/character/memories/:memoryId', async (request) => {
    const user = requireUser(request);
    const { memoryId } = parse(z.object({ memoryId: z.string().min(1).max(64) }), request.params);
    const id = await characters.requireIdForUser(user.id);
    if (!(await ctx.memory.forget(id, memoryId))) throw new HttpError(404, 'not_found', 'Souvenir introuvable.');
    return { ok: true };
  });
}
