import { type BubbleView, type InterestTag, ITEMS } from '@kokoro/shared';
import { localDay } from '../lib/clock.ts';
import type { SimEvent, SimState } from './types.ts';

/**
 * Moments spontanés : parmi les événements de la simulation, quelques-uns méritent que le
 * personnage les partage. Rares et pertinents : délais de récupération par type, plafond quotidien
 * selon le réglage de l'utilisateur, et seulement des événements réels de sa journée.
 *
 * - Utilisateur présent : le personnage le dit lui-même (bulle), si l'événement est tout frais.
 * - Utilisateur absent : notification dans l'application, datée de l'instant réel de l'événement
 *   (il la découvre à son retour ; il n'y a pas de notification push).
 */

export type NotificationFrequency = 'off' | 'rare' | 'normal';

export interface SpontaneousNotification {
  kind: string;
  title: string;
  body: string;
  priority: number;
  at: number;
}

export interface SpontaneousOutcome {
  notifications: SpontaneousNotification[];
  /** `artworkStartedAt` : la bulle montre la création commencée à cet instant (résolue à l'enregistrement). */
  bubble: { bubble: BubbleView; at: number; artworkStartedAt: number | null } | null;
}

export interface SpontaneousContext {
  name: string;
  present: boolean;
  frequency: NotificationFrequency;
  timezone: string;
  /** Notifications déjà créées, par jour local (YYYY-MM-DD). */
  notificationsByDay: Record<string, number>;
  /** Textes des notifications récentes : on ne répète pas mot pour mot la même nouvelle. */
  recentBodies?: ReadonlySet<string>;
  now: number;
}

export const DAILY_NOTIFICATION_CAP: Record<NotificationFrequency, number> = { off: 0, rare: 1, normal: 3 };
/** Un événement plus ancien n'est plus « frais » : le personnage ne va pas en parler comme s'il venait d'arriver. */
export const FRESH_EVENT_MS = 2 * 60_000;
const BUBBLE_COOLDOWN_MS = 40 * 60_000;

const HOUR = 3_600_000;
const COOLDOWNS: Record<string, number> = { passion: 0, share: 8 * HOUR, depleted: 12 * HOUR, missing: 20 * HOUR };

/** Phrase complète : l'accord de « devenu » dépend du genre et du nombre. */
const PASSION_SENTENCES: Record<InterestTag, string> = {
  reading: 'La lecture est devenue sa grande passion.',
  drawing: 'Le dessin est devenu sa grande passion.',
  nature: 'La nature est devenue sa grande passion.',
  music: 'La musique est devenue sa grande passion.',
  cooking: 'La cuisine est devenue sa grande passion.',
  games: 'Les jeux sont devenus sa grande passion.',
  stars: 'Les étoiles sont devenues sa grande passion.',
};

export const INTEREST_WORDS: Record<InterestTag, string> = {
  reading: 'la lecture',
  drawing: 'le dessin',
  nature: 'la nature',
  music: 'la musique',
  cooking: 'la cuisine',
  games: 'les jeux',
  stars: 'les étoiles',
};

interface Candidate {
  key: keyof typeof COOLDOWNS;
  kind: string;
  priority: number;
  at: number;
  /** Probabilité de retenir ce moment (rareté). */
  chance: number;
  notification: { title: string; body: string } | null;
  bubble: BubbleView | null;
  artworkStartedAt?: number;
}

const say = (text: string, expression: BubbleView['expression'], reaction: BubbleView['reaction'] = null): BubbleView => ({
  text,
  expression,
  reaction,
  source: 'script',
});

function candidatesFor(event: SimEvent, ctx: SpontaneousContext): Candidate[] {
  const { name } = ctx;
  switch (event.type) {
    case 'passion_discovered': {
      const what = INTEREST_WORDS[event.interest];
      return [
        {
          key: 'passion',
          kind: 'passion',
          priority: 0.9,
          at: event.at,
          chance: 1,
          notification: { title: `${name} s'est découvert une passion`, body: PASSION_SENTENCES[event.interest] },
          bubble: say(`Tu sais quoi ? Je crois que j'adore vraiment ${what} !`, 'joyful', 'joy'),
        },
      ];
    }
    case 'shareable': {
      const { shareable } = event;
      const intro = { artwork: 'Regarde ! ', discovery: 'Tu sais quoi ? ', story: 'Écoute ça : ', cooking: 'Mmh ! ', passion: '' }[shareable.kind];
      const title = {
        artwork: `${name} a fini un dessin`,
        discovery: `${name} a fait une découverte`,
        story: `${name} a lu une histoire`,
        cooking: `${name} a cuisiné`,
        passion: `${name} a une nouvelle`,
      }[shareable.kind];
      return [
        {
          key: 'share',
          kind: shareable.kind,
          priority: shareable.kind === 'artwork' ? 0.6 : 0.45,
          at: shareable.at,
          // Un dessin terminé se montre volontiers ; les petites découvertes, plus rarement.
          chance: shareable.kind === 'artwork' ? 0.5 : 0.3,
          notification: { title, body: `« ${shareable.text} »` },
          bubble: say(`${intro}${shareable.text}`, shareable.kind === 'discovery' ? 'surprised' : 'happy', 'joy'),
          artworkStartedAt: shareable.artworkStartedAt,
        },
      ];
    }
    case 'object_depleted': {
      const item = ITEMS[event.itemId];
      if (!item || (item.category !== 'food' && item.category !== 'drink')) return [];
      return [
        {
          key: 'depleted',
          kind: 'depleted',
          priority: 0.3,
          at: event.at,
          chance: 1,
          notification: { title: `${name} a fini « ${item.name} »`, body: 'Il n’en reste plus. Un petit cadeau ferait sûrement plaisir.' },
          bubble: say(`J'ai fini « ${item.name} »… c'était trop bon !`, 'content'),
        },
      ];
    }
    default:
      return [];
  }
}

/** Tirage déterministe propre à un événement : ne consomme pas l'aléa de la simulation. */
export function eventChance(seed: number, at: number, salt: string): number {
  let h = (seed ^ Math.floor(at / 1000)) >>> 0;
  for (let i = 0; i < salt.length; i++) h = Math.imul(h ^ salt.charCodeAt(i), 0x9e3779b1) >>> 0;
  h = Math.imul(h ^ (h >>> 16), 0x85ebca6b) >>> 0;
  h = Math.imul(h ^ (h >>> 13), 0xc2b2ae35) >>> 0;
  return ((h ^ (h >>> 16)) >>> 0) / 2 ** 32;
}

/** Choisit les moments à partager. Met à jour les délais de récupération dans `state.flags.cooldowns`. */
export function pickSpontaneous(state: SimState, events: SimEvent[], ctx: SpontaneousContext): SpontaneousOutcome {
  const cooldowns = { ...state.flags.cooldowns };
  const accepted: Candidate[] = [];
  const seenBodies = new Set(ctx.recentBodies ?? []);
  const ordered = events.flatMap((e) => candidatesFor(e, ctx));
  // Le manque ne se dit qu'en l'absence de l'utilisateur, s'il est vraiment ressenti à la fin de la période simulée.
  const lastAt = events.reduce((max, e) => Math.max(max, e.type === 'shareable' ? e.shareable.at : e.at), 0);
  if (!ctx.present && state.emotions.loneliness >= 0.65 && lastAt > 0) {
    ordered.push({
      key: 'missing',
      kind: 'missing',
      priority: 0.6,
      at: lastAt,
      chance: 1,
      notification: { title: `${ctx.name} pense à toi`, body: 'Ça fait un moment… Tu passes dire bonjour ?' },
      bubble: null,
    });
  }
  ordered.sort((a, b) => a.at - b.at);
  for (const c of ordered) {
    const last = cooldowns[c.key];
    if (last !== undefined && c.at - last < (COOLDOWNS[c.key] ?? 0)) continue;
    if (eventChance(state.seed, c.at, c.kind) >= c.chance) continue;
    if (!ctx.present && c.notification) {
      if (seenBodies.has(c.notification.body)) continue;
      seenBodies.add(c.notification.body);
    }
    accepted.push(c);
    cooldowns[c.key] = c.at;
  }

  let bubble: SpontaneousOutcome['bubble'] = null;
  const notifications: SpontaneousNotification[] = [];
  if (ctx.present) {
    const lastBubble = cooldowns.spontaneous_bubble;
    const fresh = accepted.filter((c) => c.bubble && ctx.now - c.at <= FRESH_EVENT_MS).sort((a, b) => b.priority - a.priority)[0];
    if (fresh?.bubble && (lastBubble === undefined || ctx.now - lastBubble >= BUBBLE_COOLDOWN_MS)) {
      bubble = { bubble: fresh.bubble, at: fresh.at, artworkStartedAt: fresh.artworkStartedAt ?? null };
      cooldowns.spontaneous_bubble = ctx.now;
    }
  } else {
    // Plafond quotidien : on garde les moments les plus importants de chaque jour.
    const cap = DAILY_NOTIFICATION_CAP[ctx.frequency];
    const byDay = new Map<string, Candidate[]>();
    for (const c of accepted) {
      if (!c.notification) continue;
      const day = localDay(c.at, ctx.timezone);
      byDay.set(day, [...(byDay.get(day) ?? []), c]);
    }
    for (const [day, list] of byDay) {
      const room = Math.max(0, cap - (ctx.notificationsByDay[day] ?? 0));
      for (const c of list.sort((a, b) => b.priority - a.priority).slice(0, room)) {
        if (c.notification) notifications.push({ kind: c.kind, ...c.notification, priority: c.priority, at: c.at });
      }
    }
    notifications.sort((a, b) => a.at - b.at);
  }

  state.flags.cooldowns = cooldowns;
  return { notifications, bubble };
}
