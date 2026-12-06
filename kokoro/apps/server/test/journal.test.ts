import { creationFor } from '@kokoro/shared';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { thirdPersonPast } from '../src/services/JournalService.ts';
import { interrupt } from '../src/simulation/SimulationEngine.ts';
import { createTestApp, registerUser, type TestApp, WEB_ORIGIN } from './support/testApp.ts';

const MIN = 60_000;
const HOUR = 60 * MIN;
const START = Date.parse('2026-06-01T08:00:00Z');

describe('Journal (règles)', () => {
  it('met les souvenirs à la troisième personne', () => {
    expect(thirdPersonPast("j'ai lu")).toBe('a lu');
    expect(thirdPersonPast("j'ai observé les étoiles")).toBe('a observé les étoiles');
    expect(thirdPersonPast('je me suis prélassé·e')).toBe("s'est prélassé·e");
    expect(thirdPersonPast('je suis venu·e te dire bonjour')).toBe('est venu·e te dire bonjour');
  });
});

describe('Journal et galerie (bout en bout)', () => {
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

  async function hatched(name = 'Mochi') {
    const session = await registerUser(t.app, { displayName: 'Lina' });
    const send = (url: string, payload: object = {}) =>
      t.app.inject({ method: 'POST', url, cookies: session.cookies, payload, headers: { origin: WEB_ORIGIN } });
    const get = (url: string) => t.app.inject({ method: 'GET', url, cookies: session.cookies });
    await send('/api/character/adopt');
    const hatch = await send('/api/character/hatch', { name, pronoun: 'elle' });
    return { get, characterId: hatch.json().character.id as string };
  }

  /** Activité terminée telle que la simulation l'enregistre (fin = instant du souvenir éventuel). */
  async function doneActivity(characterId: string, kind: string, roomId: string, endedAt: number) {
    await t.ctx.db.activity.create({
      data: {
        characterId,
        kind,
        roomId,
        x: 0.5,
        startedAt: new Date(endedAt - 20 * MIN),
        endsAt: new Date(endedAt),
        endedAt: new Date(endedAt),
        status: 'done',
      },
    });
  }

  it('raconte la naissance, les activités notables, les souvenirs et les créations, sans la routine', async () => {
    const { get, characterId } = await hatched();
    // Un vrai dessin, mené à son terme par la simulation (dès l'éclosion, sans laisser la vie autonome en produire d'autres).
    const { result: drawing } = await t.ctx.characters.mutate(characterId, async (loaded, now) => {
      const easel = loaded.state.objects.find((o) => o.itemId === 'easel');
      const { state, events } = interrupt(loaded.state, now, { kind: 'draw', objectId: easel?.id ?? null });
      return { state, events, result: state.activity };
    });
    expect(drawing.kind).toBe('draw');
    t.clock.current = drawing.endsAt + MIN;
    await get('/api/character');
    const artwork = await t.ctx.db.artwork.findFirstOrThrow({ where: { characterId } });
    expect(await t.ctx.db.artwork.count({ where: { characterId } })).toBe(1);

    const readAt = START + 2 * HOUR;
    await doneActivity(characterId, 'read', 'living', readAt);
    await t.ctx.db.memory.create({
      data: {
        characterId,
        type: 'episodic',
        kind: 'activity',
        content: "J'ai lu une histoire de dragon.",
        importance: 0.4,
        tags: ['read'],
        occurredAt: new Date(readAt),
      },
    });
    await doneActivity(characterId, 'stargaze', 'garden', START + 3 * HOUR);
    await doneActivity(characterId, 'eat', 'kitchen', START + 4 * HOUR);
    await t.ctx.db.event.create({
      data: { characterId, type: 'passion_discovered', payload: { interest: 'drawing' }, occurredAt: new Date(START + 5 * HOUR) },
    });

    const res = await get('/api/journal');
    expect(res.statusCode).toBe(200);
    const entries = res.json().entries as { kind: string; text: string; artworkId: string | null; at: string }[];
    const texts = entries.map((e) => e.text);
    // Du plus récent au plus ancien.
    expect([...entries].sort((a, b) => b.at.localeCompare(a.at)).map((e) => e.at)).toEqual(entries.map((e) => e.at));
    expect(entries[0]?.text).toBe("Mochi s'est découvert une passion : le dessin.");
    expect(entries.find((e) => e.kind === 'artwork')).toMatchObject({ artworkId: artwork.id, text: `Mochi a terminé un dessin : « ${artwork.title} ».` });
    expect(texts).toContain('Mochi a observé les étoiles au jardin.');
    expect(entries.find((e) => e.text.startsWith('Mochi a lu'))).toMatchObject({
      kind: 'discovery',
      text: "Mochi a lu au salon : « J'ai lu une histoire de dragon. »",
    });
    expect(texts).toContain('Mochi est arrivée dans la maison.');
    // La routine (manger) et le dessin lui-même (déjà représenté par l'œuvre) n'apparaissent pas.
    expect(texts.some((x) => x.includes('a mangé'))).toBe(false);
    expect(texts.some((x) => x.includes('a dessiné'))).toBe(false);

    // Pagination : avant l'instant de la passion, il ne reste que les entrées plus anciennes.
    const older = (await get(`/api/journal?before=${encodeURIComponent(new Date(START + 5 * HOUR).toISOString())}&limit=2`)).json().entries as {
      text: string;
    }[];
    expect(older.map((e) => e.text)).toEqual(['Mochi a observé les étoiles au jardin.', "Mochi a lu au salon : « J'ai lu une histoire de dragon. »"]);

    const gallery = (await get('/api/artworks')).json().artworks;
    expect(gallery).toHaveLength(1);
    expect(gallery[0]).toMatchObject({ id: artwork.id, subject: artwork.subject, seed: artwork.seed, title: artwork.title });
  });

  it('ne perd aucune entrée quand deux faits ont lieu au même instant, à la limite de deux pages', async () => {
    const { get, characterId } = await hatched();
    // Fin d'une activité et objet épuisé au même instant (comme à la fin d'un repas dans la simulation).
    const meal = START + 2 * HOUR;
    await doneActivity(characterId, 'read', 'living', meal);
    await t.ctx.db.event.create({ data: { characterId, type: 'object_depleted', payload: { itemId: 'bubble_tea' }, occurredAt: new Date(meal) } });
    await t.ctx.db.event.create({
      data: { characterId, type: 'passion_discovered', payload: { interest: 'reading' }, occurredAt: new Date(START + 3 * HOUR) },
    });

    const seen: string[] = [];
    let before: string | undefined;
    for (let page = 0; page < 6; page++) {
      const query = `/api/journal?limit=2${before ? `&before=${encodeURIComponent(before)}` : ''}`;
      const entries = (await get(query)).json().entries as { id: string; at: string }[];
      if (entries.length === 0) break;
      seen.push(...entries.map((e) => e.id));
      before = entries.at(-1)?.at;
    }
    const all = (await get('/api/journal?limit=100')).json().entries as { id: string }[];
    expect(all).toHaveLength(4);
    expect(seen).toEqual(all.map((e) => e.id));
  });

  it("ne montre jamais le journal ni les œuvres d'un autre personnage", async () => {
    const first = await hatched('Mochi');
    await t.ctx.db.artwork.create({
      data: { characterId: first.characterId, ...creationFor(1, START), itemId: 'easel', startedAt: new Date(START), createdAt: new Date(START + MIN) },
    });
    const second = await hatched('Pomme');
    const journal = (await second.get('/api/journal')).json().entries as { text: string }[];
    expect(journal.every((e) => !e.text.includes('Mochi'))).toBe(true);
    expect((await second.get('/api/artworks')).json().artworks).toEqual([]);
  });

  it('refuse les requêtes anonymes et les paramètres invalides', async () => {
    const { get } = await hatched();
    expect((await t.app.inject({ method: 'GET', url: '/api/journal' })).statusCode).toBe(401);
    expect((await t.app.inject({ method: 'GET', url: '/api/artworks' })).statusCode).toBe(401);
    expect((await get('/api/journal?limit=0')).statusCode).toBe(400);
    expect((await get('/api/journal?limit=500')).statusCode).toBe(400);
    expect((await get('/api/journal?before=hier')).statusCode).toBe(400);
    expect((await get('/api/artworks?other=1')).statusCode).toBe(400);
  });
});
