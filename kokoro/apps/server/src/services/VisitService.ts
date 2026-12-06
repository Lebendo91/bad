import { type AbsenceView, ACTIVITIES, type ActivityKind, type BubbleView, type InterestTag, type RewardView, type VisitView } from '@kokoro/shared';
import type { ConversationEngine } from '../AI/ConversationEngine.ts';
import { applyEmotionDeltas, appraiseReturn } from '../AI/EmotionEngine.ts';
import type { ProviderLogger } from '../AI/GroqProvider.ts';
import type { MemoryEngine } from '../AI/MemoryEngine.ts';
import type { Db } from '../db.ts';
import type { User } from '../generated/prisma/client.ts';
import { type Clock, localDay } from '../lib/clock.ts';
import { SeededRandom } from '../lib/rng.ts';
import { greetBark, patBark } from '../simulation/barks.ts';
import { interrupt, isAsleep, reanchor } from '../simulation/SimulationEngine.ts';
import { INTEREST_WORDS } from '../simulation/spontaneous.ts';
import type { SimEvent } from '../simulation/types.ts';
import { readSettings } from './AuthService.ts';
import type { CharacterService } from './CharacterService.ts';
import { toCharacterView } from './views.ts';

const HOUR = 3_600_000;
const DAY = 24 * HOUR;
/** En dessous, l'utilisateur ne « revient » pas : il a juste rechargé la page ou changé d'onglet. */
export const VISIT_GAP_MS = 30 * 60_000;
/** Au-delà, le personnage vient l'accueillir et ressent l'absence. */
export const GREET_AFTER_MS = 2 * HOUR;
const CONSOLIDATE_EVERY_MS = 20 * HOUR;
const MAX_HIGHLIGHTS = 5;

/** Étoiles de la première visite du jour : 5, puis +1 par jour consécutif (plafonné). */
export const rewardFor = (streakDays: number): number => 5 + Math.min(Math.max(streakDays, 1) - 1, 6);

/**
 * Ouverture de l'application : rattrapage de la simulation pendant l'absence (calculée comme une
 * absence), récompense quotidienne et série de jours, accueil du personnage, résumé de ce qui
 * s'est passé, et consolidation de la mémoire une fois par jour.
 */
export class VisitService {
  constructor(
    private readonly db: Db,
    private readonly clock: Clock,
    private readonly characters: CharacterService,
    private readonly conversation: ConversationEngine,
    private readonly memory: MemoryEngine,
    private readonly logger: ProviderLogger,
  ) {}

  async visit(user: User): Promise<VisitView> {
    const id = await this.characters.findIdForUser(user.id);
    if (!id) return { character: null, absence: null, reward: null, bubble: null, unreadNotifications: 0 };

    const before = await this.db.character.findUniqueOrThrow({ where: { id }, select: { status: true, relationship: { select: { lastVisitAt: true } } } });
    const lastVisitAt = before.relationship?.lastVisitAt?.getTime() ?? null;
    const now = this.clock.now();
    // Une seule visite compte, même si plusieurs onglets s'ouvrent en même temps (comparer-et-écrire).
    const isReturn =
      before.status === 'alive' &&
      lastVisitAt !== null &&
      now - lastVisitAt >= VISIT_GAP_MS &&
      (
        await this.db.relationship.updateMany({
          where: { characterId: id, lastVisitAt: new Date(lastVisitAt) },
          data: { lastVisitAt: new Date(now), totalVisits: { increment: 1 } },
        })
      ).count === 1;

    if (!isReturn || lastVisitAt === null) {
      const character = await this.characters.view(user.id);
      const reward = character?.status === 'alive' ? await this.dailyReward(user, id, now) : null;
      return { character, absence: null, reward, bubble: null, unreadNotifications: await this.unread(user.id) };
    }

    const awayMs = now - lastVisitAt;
    const { loaded, result } = await this.characters.mutate(id, async (current, at) => {
      let state = reanchor(current.state, at);
      let events: SimEvent[] = [];
      const sleeping = isAsleep(state, at);
      let sulky = false;
      if (awayMs >= GREET_AFTER_MS) {
        const appraisal = appraiseReturn(awayMs / HOUR, state.traits, state.affection);
        sulky = appraisal.sulky;
        state.emotions = applyEmotionDeltas(state.emotions, appraisal.deltas, state.traits, sleeping ? 0.3 : 1);
        if (!sleeping) {
          ({ state, events } = interrupt(state, at, { kind: 'greet_user', objectId: null }));
          state.flags.lastGreetAt = at;
        }
      }
      const since = state.flags.lastConsolidationAt;
      const consolidate = since === null || at - since >= CONSOLIDATE_EVERY_MS;
      if (consolidate) state.flags.lastConsolidationAt = at;
      const rng = new SeededRandom(state.seed, state.rngCounter);
      const fallback = sleeping ? patBark(state.traits, true, false, rng) : greetBark(state.traits, awayMs / HOUR, sulky, state.pronoun, rng);
      state.rngCounter = rng.counter;
      return { state, events, result: { sleeping, fallback, consolidate, since } };
    });

    const absence = await this.absenceSummary(id, lastVisitAt, now);
    const reward = await this.dailyReward(user, id, now);
    if (result.consolidate) {
      await this.memory.consolidate(id, now, result.since, loaded.state.pronoun).catch((error: unknown) => {
        this.logger.warn({ detail: error instanceof Error ? error.message : 'unknown' }, 'Consolidation de la mémoire en échec');
      });
    }

    let bubble: BubbleView | null = result.fallback;
    // On ne réveille pas un personnage endormi pour qu'il dise bonjour : il sourit dans son sommeil.
    if (!result.sleeping && awayMs >= GREET_AFTER_MS) {
      bubble = await this.conversation.react(user, loaded, this.returnSituation(user, awayMs, absence), result.fallback);
    } else if (!result.sleeping) {
      bubble = null;
    }
    return { character: toCharacterView(loaded, this.clock.now()), absence, reward, bubble, unreadNotifications: await this.unread(user.id) };
  }

  /** Série de jours et étoiles du jour, chacune attribuée une seule fois (écritures conditionnelles). */
  private async dailyReward(user: User, characterId: string, now: number): Promise<RewardView | null> {
    const { timezone } = readSettings(user.settings);
    const today = localDay(now, timezone);
    const yesterday = localDay(now - DAY, timezone);
    const rel = await this.db.relationship.findUnique({ where: { characterId } });
    if (!rel) return null;
    let streak = rel.streakDays;
    if (rel.lastVisitDay !== today) {
      const next = rel.lastVisitDay === yesterday ? rel.streakDays + 1 : 1;
      const { count } = await this.db.relationship.updateMany({
        where: { characterId, lastVisitDay: rel.lastVisitDay },
        data: { streakDays: next, lastVisitDay: today },
      });
      streak = count === 1 ? next : ((await this.db.relationship.findUnique({ where: { characterId } }))?.streakDays ?? next);
    }
    const gained = rewardFor(streak);
    const { count } = await this.db.user.updateMany({
      where: { id: user.id, OR: [{ lastRewardDay: null }, { lastRewardDay: { not: today } }] },
      data: { stars: { increment: gained }, lastRewardDay: today },
    });
    if (count === 0) return null;
    const fresh = await this.db.user.findUniqueOrThrow({ where: { id: user.id }, select: { stars: true } });
    return { gained, stars: fresh.stars, streakDays: streak };
  }

  /** Uniquement des faits de la simulation : passions, moments marquants, objets terminés. */
  private async absenceSummary(characterId: string, from: number, to: number): Promise<AbsenceView> {
    const range = { gt: new Date(from), lte: new Date(to) };
    const [activities, journal, moments, notifications] = await Promise.all([
      this.db.activity.findMany({ where: { characterId, status: 'done', endedAt: range }, select: { kind: true } }),
      this.db.event.findMany({
        where: { characterId, occurredAt: range, type: { in: ['passion_discovered', 'object_depleted'] } },
        orderBy: { occurredAt: 'asc' },
      }),
      this.db.memory.findMany({
        where: { characterId, type: 'episodic', kind: 'activity', archived: false, occurredAt: range },
        orderBy: [{ importance: 'desc' }, { occurredAt: 'desc' }],
        take: 3,
      }),
      this.db.notification.count({ where: { characterId, createdAt: range } }),
    ]);

    const highlights: string[] = [];
    for (const e of journal) {
      const payload = e.payload as Record<string, unknown>;
      if (e.type === 'passion_discovered')
        highlights.push(`Je me suis découvert une passion pour ${INTEREST_WORDS[payload.interest as InterestTag] ?? 'quelque chose'} !`);
    }
    highlights.push(...moments.map((m) => m.content));
    for (const e of journal) {
      const payload = e.payload as Record<string, unknown>;
      if (e.type === 'object_depleted') highlights.push(`J'ai fini « ${String(payload.itemName ?? 'quelque chose')} ».`);
    }

    const counts = new Map<ActivityKind, number>();
    for (const a of activities) {
      const kind = a.kind as ActivityKind;
      if (kind in ACTIVITIES && kind !== 'idle' && kind !== 'greet_user') counts.set(kind, (counts.get(kind) ?? 0) + 1);
    }
    return {
      awayMinutes: Math.round((to - from) / 60_000),
      highlights: [...new Set(highlights)].slice(0, MAX_HIGHLIGHTS),
      activities: [...counts.entries()].sort((a, b) => b[1] - a[1]).map(([kind, count]) => ({ kind, count })),
      newNotifications: notifications,
    };
  }

  private returnSituation(user: User, awayMs: number, absence: AbsenceView): string {
    const hours = awayMs / HOUR;
    const duration = hours >= 48 ? `${Math.round(hours / 24)} jours` : hours >= 1.5 ? `${Math.round(hours)} heures` : 'un moment';
    const happened = absence.highlights.length > 0 ? ` Pendant ce temps : ${absence.highlights.join(' ')}` : '';
    return `${user.displayName} revient te voir après ${duration} d'absence.${happened} Accueille cette personne naturellement ; tu peux évoquer un de ces moments si ça vient tout seul.`;
  }

  private unread(userId: string): Promise<number> {
    return this.db.notification.count({ where: { userId, readAt: null } });
  }
}
