import type { VisitView } from '@kokoro/shared';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { appendCharacterMessage } from '../src/AI/ConversationEngine.ts';
import { localDay } from '../src/lib/clock.ts';
import { PresenceTracker } from '../src/services/PresenceTracker.ts';
import { rewardFor } from '../src/services/VisitService.ts';
import { DAILY_NOTIFICATION_CAP, pickSpontaneous, type SpontaneousContext } from '../src/simulation/spontaneous.ts';
import type { SimEvent } from '../src/simulation/types.ts';
import { makeState, T0 } from './support/fixtures.ts';
import { createTestApp, ManualClock, registerUser, type TestApp, WEB_ORIGIN } from './support/testApp.ts';

const MIN = 60_000;
const HOUR = 60 * MIN;
const DAY = 24 * HOUR;
/** 2026-06-01 10:00 à Paris. */
const START = Date.parse('2026-06-01T08:00:00Z');

let t: TestApp;
beforeAll(async () => {
  t = await createTestApp({ clockStart: START });
});
afterAll(async () => {
  await t.cleanup();
});
beforeEach(() => {
  t.clock.current = START;
});

async function hatched(settings?: { notificationFrequency: 'off' | 'rare' | 'normal' }) {
  const session = await registerUser(t.app, { displayName: 'Lina' });
  const send = (method: 'POST' | 'PATCH', url: string, payload: object = {}) =>
    t.app.inject({ method, url, cookies: session.cookies, payload, headers: { origin: WEB_ORIGIN } });
  if (settings) await send('PATCH', '/api/me/settings', settings);
  await send('POST', '/api/character/adopt');
  const hatch = await send('POST', '/api/character/hatch', { name: 'Mochi', pronoun: 'elle' });
  const visit = async () => {
    const res = await send('POST', '/api/visit');
    expect(res.statusCode).toBe(200);
    return res.json() as VisitView;
  };
  const get = (url: string) => t.app.inject({ method: 'GET', url, cookies: session.cookies });
  return { ...session, send, get, visit, characterId: hatch.json().character.id as string };
}

describe('Retour de l’utilisateur', () => {
  it('résume l’absence à partir de la simulation, accueille, et ne compte la visite qu’une fois', async () => {
    const { visit, characterId } = await hatched();
    t.clock.advance(10 * HOUR); // 20h à Paris : éveillé
    const [a, b] = await Promise.all([visit(), visit()]);
    const result = a.absence ? a : b;
    const other = a.absence ? b : a;
    expect(other.absence).toBeNull();

    expect(result.absence?.awayMinutes).toBe(600);
    expect(result.absence?.activities.length).toBeGreaterThan(0);
    // Les moments cités viennent des souvenirs réellement créés pendant l'absence.
    const memories = await t.ctx.db.memory.findMany({ where: { characterId, kind: 'activity' }, select: { content: true } });
    for (const line of result.absence?.highlights ?? []) {
      if (line.startsWith("J'ai fini") || line.startsWith('Je me suis découvert')) continue;
      expect(memories.map((m) => m.content)).toContain(line);
    }
    expect(result.bubble).toMatchObject({ source: 'script' });
    // Le soir, une sieste est possible : on ne réveille pas le personnage pour dire bonjour.
    const napping = result.bubble?.expression === 'asleep';
    expect(result.character?.activity.kind).toBe(napping ? 'nap' : 'greet_user');

    const rel = await t.ctx.db.relationship.findUniqueOrThrow({ where: { characterId } });
    expect(rel.totalVisits).toBe(2); // l'éclosion + ce retour
    const greetings = await t.ctx.db.message.count({ where: { conversation: { characterId }, initiative: true } });
    expect(greetings).toBe(napping ? 0 : 1);
  });

  it('ne fait pas de résumé pour une courte absence', async () => {
    const { visit } = await hatched();
    t.clock.advance(10 * MIN);
    const result = await visit();
    expect(result.absence).toBeNull();
    expect(result.bubble).toBeNull();
  });

  it('ne réveille pas un personnage endormi pour dire bonjour', async () => {
    const { visit } = await hatched();
    t.clock.current = Date.parse('2026-06-02T01:00:00Z'); // 3h du matin à Paris
    const result = await visit();
    expect(result.character?.activity.kind).toBe('sleep');
    expect(result.bubble?.expression).toBe('asleep');
  });

  it('donne les étoiles du jour une seule fois et suit la série de jours', async () => {
    const { visit } = await hatched();
    const day1 = await visit();
    expect(day1.reward).toMatchObject({ gained: rewardFor(1), streakDays: 1, stars: 40 + rewardFor(1) });
    expect((await visit()).reward).toBeNull();

    t.clock.advance(DAY);
    const [x, y] = await Promise.all([visit(), visit()]);
    const day2 = x.reward ?? y.reward;
    expect([x.reward, y.reward].filter(Boolean)).toHaveLength(1);
    expect(day2).toMatchObject({ gained: rewardFor(2), streakDays: 2 });

    t.clock.advance(3 * DAY);
    expect((await visit()).reward).toMatchObject({ gained: rewardFor(1), streakDays: 1 });
  });
});

describe('Moments spontanés (règles)', () => {
  const ctx = (overrides: Partial<SpontaneousContext> = {}): SpontaneousContext => ({
    name: 'Mochi',
    present: false,
    frequency: 'normal',
    timezone: 'Europe/Paris',
    notificationsByDay: {},
    now: T0 + 10 * HOUR,
    ...overrides,
  });
  const passion = (at: number): SimEvent => ({ type: 'passion_discovered', interest: 'music', at });
  const depleted = (at: number): SimEvent => ({ type: 'object_depleted', objectId: 'o', itemId: 'strawberry_cake', at });

  it('absent : notification datée de l’instant réel ; présent : il le dit lui-même si c’est tout frais', () => {
    const away = pickSpontaneous(makeState(), [passion(T0 + HOUR)], ctx());
    expect(away.notifications).toEqual([expect.objectContaining({ kind: 'passion', at: T0 + HOUR, body: 'La musique est devenue sa grande passion.' })]);
    expect(away.bubble).toBeNull();

    const now = T0 + HOUR + 30_000;
    const here = pickSpontaneous(makeState(), [passion(T0 + HOUR)], ctx({ present: true, now }));
    expect(here.notifications).toEqual([]);
    expect(here.bubble?.bubble.text).toContain('la musique');

    const stale = pickSpontaneous(makeState(), [passion(T0 + HOUR)], ctx({ present: true, now: T0 + 3 * HOUR }));
    expect(stale.bubble).toBeNull();
  });

  it('respecte le réglage et le plafond quotidien, en gardant le plus important', () => {
    const events = [depleted(T0 + HOUR), passion(T0 + 2 * HOUR)];
    expect(pickSpontaneous(makeState(), events, ctx({ frequency: 'off' })).notifications).toEqual([]);
    const rare = pickSpontaneous(makeState(), events, ctx({ frequency: 'rare' }));
    expect(rare.notifications.map((n) => n.kind)).toEqual(['passion']);
    const day = localDay(T0, 'Europe/Paris');
    expect(pickSpontaneous(makeState(), events, ctx({ notificationsByDay: { [day]: DAILY_NOTIFICATION_CAP.normal } })).notifications).toEqual([]);
  });

  it('ne se répète pas : délai de récupération par type', () => {
    const state = makeState();
    const first = pickSpontaneous(state, [depleted(T0 + HOUR)], ctx());
    expect(first.notifications).toHaveLength(1);
    const again = pickSpontaneous(state, [depleted(T0 + 3 * HOUR)], ctx());
    expect(again.notifications).toHaveLength(0);
    expect(pickSpontaneous(state, [depleted(T0 + 14 * HOUR)], ctx()).notifications).toHaveLength(1);
  });

  it('ne répète pas mot pour mot une nouvelle récente', () => {
    const first = pickSpontaneous(makeState(), [depleted(T0 + HOUR)], ctx());
    const body = first.notifications[0]?.body ?? '';
    expect(pickSpontaneous(makeState(), [depleted(T0 + HOUR)], ctx({ recentBodies: new Set([body]) })).notifications).toEqual([]);
  });
});

describe('Moments spontanés (bout en bout)', () => {
  it('pendant une longue absence : notifications datées, plafonnées par jour ; aucune si désactivées', async () => {
    const normal = await hatched();
    const off = await hatched({ notificationFrequency: 'off' });
    t.clock.advance(3 * DAY);
    await normal.visit();
    await off.visit();
    const notes = await t.ctx.db.notification.findMany({ where: { characterId: normal.characterId } });
    const byDay = new Map<string, number>();
    for (const n of notes) {
      expect(n.createdAt.getTime()).toBeGreaterThan(START);
      expect(n.createdAt.getTime()).toBeLessThanOrEqual(t.clock.now());
      const day = localDay(n.createdAt.getTime(), 'Europe/Paris');
      byDay.set(day, (byDay.get(day) ?? 0) + 1);
    }
    for (const count of byDay.values()) expect(count).toBeLessThanOrEqual(DAILY_NOTIFICATION_CAP.normal);
    expect(await t.ctx.db.notification.count({ where: { characterId: off.characterId } })).toBe(0);
  });

  it('le fil renvoie les prises de parole récentes et les notifications, qu’on peut marquer lues', async () => {
    const { get, send, characterId, user } = await hatched();
    const since = new Date(t.clock.now()).toISOString();
    t.clock.advance(MIN);
    await appendCharacterMessage(
      t.ctx.db,
      characterId,
      { text: 'Regarde ! J’ai dessiné un chat.', expression: 'happy', reaction: 'joy', source: 'script' },
      t.clock.now(),
    );
    await t.ctx.db.notification.create({
      data: { userId: user.id, characterId, kind: 'artwork', title: 'Mochi a fini un dessin', body: '…', createdAt: new Date(t.clock.now()) },
    });

    const feed = (await get(`/api/feed?after=${encodeURIComponent(since)}`)).json();
    expect(feed.messages.map((m: { content: string }) => m.content)).toEqual(['Regarde ! J’ai dessiné un chat.']);
    expect(feed.unreadNotifications).toBe(1);
    expect((await send('POST', '/api/notifications/read', {})).json().updated).toBe(1);
    expect((await get('/api/feed')).json().unreadNotifications).toBe(0);
  });
});

describe('Présence', () => {
  it('l’utilisateur est présent tant qu’il donne signe de vie, puis réputé parti', () => {
    const clock = new ManualClock(T0);
    const presence = new PresenceTracker(clock, 75_000);
    expect(presence.isPresent('c')).toBe(false);
    presence.touch('c');
    clock.advance(60_000);
    expect(presence.isPresent('c')).toBe(true);
    clock.advance(30_000);
    expect(presence.isPresent('c')).toBe(false);
    expect(presence.leftAt('c')).toBe(T0 + 75_000);
  });

  it('le rattrapage d’une absence est simulé comme une absence', async () => {
    const { get, characterId } = await hatched();
    await get('/api/character');
    expect(t.ctx.presence.isPresent(characterId)).toBe(true);
    t.clock.advance(20_000);
    await get('/api/character');
    expect(t.ctx.presence.simulatedPresence(characterId)).toBe(true);
    t.clock.advance(5 * HOUR);
    expect(t.ctx.presence.isPresent(characterId)).toBe(false);
    await t.ctx.characters.sync(characterId);
    expect(t.ctx.presence.simulatedPresence(characterId)).toBe(false);
  });
});

describe('Consolidation de la mémoire', () => {
  it('résume les activités répétées en habitude, archive l’anodin, épargne les souvenirs épinglés', async () => {
    const { characterId } = await hatched();
    const now = t.clock.now();
    const old = (days: number) => new Date(now - days * DAY);
    for (let i = 0; i < 5; i++) {
      await t.ctx.memory.store(characterId, {
        type: 'episodic',
        kind: 'activity',
        content: `J'ai dessiné le dessin numéro ${i}.`,
        importance: i === 3 ? 0.6 : 0.3,
        tags: ['draw', 'drawing'],
        occurredAt: old(10 + i),
      });
    }
    const weak = await t.ctx.memory.store(characterId, {
      type: 'episodic',
      kind: 'activity',
      content: 'Je me suis posée un instant.',
      importance: 0.1,
      tags: ['idle'],
      occurredAt: old(30),
    });
    const pinned = await t.ctx.memory.store(characterId, {
      type: 'episodic',
      kind: 'gift',
      content: 'Mon premier cadeau.',
      importance: 0.1,
      pinned: true,
      occurredAt: old(30),
    });
    await t.ctx.db.memory.updateMany({ where: { id: { in: [weak.id, pinned.id] } }, data: { strength: 0.2 } });

    const report = await t.ctx.memory.consolidate(characterId, now, now - DAY, 'elle');
    expect(report.habits).toBe(1);
    const habit = await t.ctx.db.memory.findFirstOrThrow({ where: { characterId, dedupeKey: 'habit:draw' } });
    expect(habit.content).toBe("J'ai dessiné 5 fois ces derniers temps : c'est devenu une habitude.");
    expect(habit.type).toBe('personal');
    const drawings = await t.ctx.db.memory.findMany({ where: { characterId, kind: 'activity', tags: { has: 'draw' } } });
    expect(drawings.filter((m) => !m.archived).map((m) => m.content)).toEqual(["J'ai dessiné le dessin numéro 3."]);
    expect(drawings.filter((m) => m.archived).every((m) => m.consolidatedIntoId === habit.id)).toBe(true);
    expect((await t.ctx.db.memory.findUniqueOrThrow({ where: { id: weak.id } })).archived).toBe(true);
    const keptPinned = await t.ctx.db.memory.findUniqueOrThrow({ where: { id: pinned.id } });
    expect(keptPinned).toMatchObject({ archived: false, strength: 0.2 });
  });
});
