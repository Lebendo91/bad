import { ARTWORK_INFO, ARTWORK_SUBJECTS, creationFor, type WorldView } from '@kokoro/shared';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { appendCharacterMessage } from '../src/AI/ConversationEngine.ts';
import { SpontaneousService } from '../src/services/SpontaneousService.ts';
import { advance, interrupt } from '../src/simulation/SimulationEngine.ts';
import { eventChance, pickSpontaneous } from '../src/simulation/spontaneous.ts';
import type { SimEvent, SimState } from '../src/simulation/types.ts';
import { makeState, T0 } from './support/fixtures.ts';
import { createTestApp, registerUser, type TestApp, WEB_ORIGIN } from './support/testApp.ts';

const MIN = 60_000;
const HOUR = 60 * MIN;
/** 2026-06-01 10:00 à Paris. */
const START = Date.parse('2026-06-01T08:00:00Z');

const completedDraws = (events: SimEvent[]) =>
  events.filter((e): e is Extract<SimEvent, { type: 'activity_completed' }> => e.type === 'activity_completed' && e.activity.kind === 'draw');

/** Fait dessiner le personnage au chevalet, tout de suite (comme une suggestion acceptée). */
function startDrawing(state: SimState, at: number) {
  const easel = state.objects.find((o) => o.itemId === 'easel');
  if (!easel) throw new Error("pas de chevalet dans l'état de test");
  return interrupt(state, at, { kind: 'draw', objectId: easel.id });
}

describe('Créations (règles)', () => {
  it('la création est une fonction pure du personnage et du début du dessin', () => {
    const a = creationFor(1234, T0);
    expect(creationFor(1234, T0)).toEqual(a);
    expect(ARTWORK_SUBJECTS).toContain(a.subject);
    expect(a.title).toBe(ARTWORK_INFO[a.subject].title);
    // La graine tient dans une colonne INTEGER (entier signé 32 bits).
    for (let i = 0; i < 200; i++) {
      const { seed } = creationFor(2 ** 31 - 1 - i, T0 + i * 7919_000);
      expect(seed).toBeGreaterThanOrEqual(0);
      expect(seed).toBeLessThanOrEqual(2 ** 31 - 1);
    }
    // Des sujets variés d'un dessin à l'autre.
    const subjects = new Set(Array.from({ length: 60 }, (_, i) => creationFor(1234, T0 + i * HOUR).subject));
    expect(subjects.size).toBeGreaterThanOrEqual(8);
  });

  it('un dessin mené à son terme produit la création annoncée pendant le dessin, et un souvenir qui la décrit', () => {
    const { state } = startDrawing(advance(makeState(), T0 + HOUR).state, T0 + HOUR + 1000);
    expect(state.activity.kind).toBe('draw');
    const expected = creationFor(state.seed, state.activity.startedAt);

    const after = advance(state, state.activity.endsAt + MIN);
    const [draw] = completedDraws(after.events);
    expect(draw?.artwork).toEqual(expected);
    expect(draw?.memory).toBe(`J'ai dessiné ${ARTWORK_INFO[expected.subject].phrase}.`);
    const shared = after.events.find((e) => e.type === 'shareable');
    expect(shared?.type === 'shareable' && shared.shareable).toMatchObject({ kind: 'artwork', artworkStartedAt: state.activity.startedAt });
  });

  it('un dessin interrompu ne produit rien', () => {
    const { state } = startDrawing(advance(makeState(), T0 + HOUR).state, T0 + HOUR + 1000);
    const halfway = (state.activity.startedAt + state.activity.endsAt) / 2;
    const { events } = interrupt(state, halfway, { kind: 'relax', objectId: null });
    const [draw] = completedDraws(events);
    expect(draw).toBeDefined();
    expect(draw?.artwork).toBeNull();
    expect(events.some((e) => e.type === 'shareable')).toBe(false);
  });

  it('les dessins de la vie autonome produisent aussi des créations', () => {
    const { events } = advance(makeState(), T0 + 72 * HOUR);
    const draws = completedDraws(events);
    expect(draws.length).toBeGreaterThan(0);
    for (const d of draws) expect(d.artwork).toEqual(creationFor(makeState().seed, d.activity.startedAt));
  });

  it('présent : la bulle « Regarde ! » renvoie vers la création', () => {
    const state = makeState();
    // Un instant où le tirage propre à l'événement retient ce moment.
    let at = T0;
    while (eventChance(state.seed, at, 'artwork') >= 0.5) at += 1000;
    const outcome = pickSpontaneous(
      state,
      [{ type: 'shareable', shareable: { kind: 'artwork', text: "J'ai dessiné un chat.", at, artworkStartedAt: at - HOUR } }],
      {
        name: 'Mochi',
        present: true,
        frequency: 'normal',
        timezone: 'Europe/Paris',
        notificationsByDay: {},
        now: at + 1000,
      },
    );
    expect(outcome.bubble?.bubble.text).toBe("Regarde ! J'ai dessiné un chat.");
    expect(outcome.bubble?.artworkStartedAt).toBe(at - HOUR);
  });
});

describe('Créations (bout en bout)', () => {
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

  async function hatched() {
    const session = await registerUser(t.app, { displayName: 'Lina' });
    const send = (method: 'POST' | 'PATCH', url: string, payload: object = {}) =>
      t.app.inject({ method, url, cookies: session.cookies, payload, headers: { origin: WEB_ORIGIN } });
    const get = (url: string) => t.app.inject({ method: 'GET', url, cookies: session.cookies });
    await send('POST', '/api/character/adopt');
    const hatch = await send('POST', '/api/character/hatch', { name: 'Mochi', pronoun: 'elle' });
    return { ...session, send, get, characterId: hatch.json().character.id as string };
  }

  it("enregistre une seule œuvre par dessin terminé, et l'envoie avec le monde", async () => {
    const { get, characterId } = await hatched();
    const { result: drawing } = await t.ctx.characters.mutate(characterId, async (loaded, now) => {
      const { state, events } = startDrawing(loaded.state, now);
      return { state, events, result: state.activity };
    });
    expect(drawing.kind).toBe('draw');
    const expected = creationFor((await t.ctx.db.character.findUniqueOrThrow({ where: { id: characterId } })).seed, drawing.startedAt);

    // Pendant le dessin : rien n'est encore enregistré, mais la toile sait ce qui se dessine.
    t.clock.current = (drawing.startedAt + drawing.endsAt) / 2;
    const during = (await get('/api/character')).json().character;
    expect(during.activity.creation).toEqual(expected);
    expect(await t.ctx.db.artwork.count({ where: { characterId } })).toBe(0);

    t.clock.current = drawing.endsAt + MIN;
    await get('/api/character');
    await get('/api/character');
    const rows = await t.ctx.db.artwork.findMany({ where: { characterId } });
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ subject: expected.subject, seed: expected.seed, title: expected.title, itemId: 'easel' });
    expect(rows[0]?.startedAt.getTime()).toBe(drawing.startedAt);

    const world = (await get('/api/world')).json().world as WorldView;
    expect(world.artworks[0]).toMatchObject({ id: rows[0]?.id, subject: expected.subject, seed: expected.seed });

    const memories = await t.ctx.db.memory.findMany({ where: { characterId, kind: 'activity' } });
    expect(memories.map((m) => m.content)).toContain(`J'ai dessiné ${ARTWORK_INFO[expected.subject].phrase}.`);
  });

  it('montre la création dans sa bulle, et le fil la renvoie', async () => {
    const { get, characterId } = await hatched();
    const startedAt = t.clock.now() - HOUR;
    const art = creationFor(1, startedAt);
    await t.ctx.db.artwork.create({ data: { characterId, ...art, itemId: 'easel', startedAt: new Date(startedAt), createdAt: new Date(t.clock.now()) } });

    const loaded = await t.ctx.characters.sync(characterId);
    let at = t.clock.now() - 30_000;
    while (eventChance(loaded.state.seed, at, 'artwork') >= 0.5) at += 500;
    const since = new Date(at - 1000).toISOString();
    const extra = await new SpontaneousService(t.ctx.db).consider(
      loaded,
      loaded.state,
      [{ type: 'shareable', shareable: { kind: 'artwork', text: "J'ai dessiné un chat.", at, artworkStartedAt: startedAt } }],
      t.clock.now(),
      true,
    );
    expect(extra).toBeDefined();
    if (extra) await t.ctx.db.$transaction(extra);

    const feed = (await get(`/api/feed?after=${encodeURIComponent(since)}`)).json();
    expect(feed.messages).toHaveLength(1);
    expect(feed.messages[0]).toMatchObject({ content: "Regarde ! J'ai dessiné un chat.", artwork: { subject: art.subject, seed: art.seed } });
    const history = (await get('/api/chat/history')).json();
    expect(history.messages.at(-1).artwork).toMatchObject({ subject: art.subject });
  });

  it('un message sans création garde artwork à null (messages existants inchangés)', async () => {
    const { characterId } = await hatched();
    const message = await appendCharacterMessage(
      t.ctx.db,
      characterId,
      { text: 'Coucou', expression: 'happy', reaction: null, source: 'script' },
      t.clock.now(),
    );
    expect(message.artworkId).toBeNull();
  });
});

describe('Atelier ajouté aux mondes existants', () => {
  let t: TestApp;
  beforeAll(async () => {
    t = await createTestApp({ clockStart: START });
  });
  afterAll(async () => {
    await t.cleanup();
  });

  it("ajoute l'atelier une seule fois, sans toucher aux autres pièces ni aux objets", async () => {
    const session = await registerUser(t.app, { displayName: 'Lina' });
    const send = (url: string, payload: object = {}) =>
      t.app.inject({ method: 'POST', url, cookies: session.cookies, payload, headers: { origin: WEB_ORIGIN } });
    await send('/api/character/adopt');
    const characterId = (await send('/api/character/hatch', { name: 'Mochi', pronoun: 'elle' })).json().character.id as string;

    // Monde créé avant la refonte : pas d'atelier (on retire celui de ce personnage de test).
    const world = await t.ctx.db.world.findUniqueOrThrow({ where: { characterId } });
    await t.ctx.db.room.deleteMany({ where: { worldId: world.id, key: 'atelier' } });
    const before = await t.ctx.db.worldObject.findMany({ where: { room: { worldId: world.id } }, orderBy: { id: 'asc' } });
    expect(before).toHaveLength(12);

    // Deux chargements simultanés : un seul atelier est créé, sans erreur.
    await Promise.all([t.ctx.characters.sync(characterId), t.ctx.characters.sync(characterId)]);
    await t.ctx.characters.sync(characterId);

    const rooms = await t.ctx.db.room.findMany({ where: { worldId: world.id }, include: { objects: true } });
    expect(rooms.filter((r) => r.key === 'atelier')).toHaveLength(1);
    expect(rooms.find((r) => r.key === 'atelier')?.objects).toHaveLength(7);
    const after = await t.ctx.db.worldObject.findMany({ where: { id: { in: before.map((o) => o.id) } }, orderBy: { id: 'asc' } });
    expect(after.map((o) => [o.id, o.roomId, o.slotId, o.itemId])).toEqual(before.map((o) => [o.id, o.roomId, o.slotId, o.itemId]));
  });
});
