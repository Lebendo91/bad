import { WITCH_HAIR_COLORS, WITCH_OUTFIT_COLORS } from '@kokoro/shared';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createTestApp, registerUser, type TestApp, WEB_ORIGIN } from './support/testApp.ts';

const HOUR = 3_600_000;
/** 2026-06-01 09:00 à Paris. */
const START = Date.parse('2026-06-01T07:00:00Z');

let t: TestApp;
beforeAll(async () => {
  t = await createTestApp({ clockStart: START });
});
afterAll(async () => {
  await t.cleanup();
});

const get = (url: string, cookies: Record<string, string>) => t.app.inject({ method: 'GET', url, cookies });
const send = (method: 'POST' | 'PATCH' | 'DELETE', url: string, cookies: Record<string, string>, payload: object = {}) =>
  t.app.inject({ method, url, cookies, payload, headers: { origin: WEB_ORIGIN } });

async function hatched(name = 'Mochi', pronoun: 'il' | 'elle' | 'iel' = 'elle') {
  const session = await registerUser(t.app);
  expect((await send('POST', '/api/character/adopt', session.cookies)).statusCode).toBe(201);
  const res = await send('POST', '/api/character/hatch', session.cookies, { name, pronoun });
  expect(res.statusCode).toBe(200);
  return { ...session, character: res.json().character };
}

describe('Naissance du personnage', () => {
  it('adopte un œuf avec un monde et un inventaire de départ (idempotent)', async () => {
    const { cookies, user } = await registerUser(t.app);
    expect((await get('/api/character', cookies)).json()).toEqual({ character: null });
    const first = await send('POST', '/api/character/adopt', cookies);
    expect(first.json().character.status).toBe('egg');
    const again = await send('POST', '/api/character/adopt', cookies);
    expect(again.json().character.id).toBe(first.json().character.id);

    const world = await t.ctx.db.world.findFirstOrThrow({
      where: { characterId: first.json().character.id },
      include: { rooms: { include: { objects: true } } },
    });
    expect(world.rooms.map((r) => r.key).sort()).toEqual(['atelier', 'bedroom', 'garden', 'kitchen', 'living']);
    // 12 meubles dans les 4 pièces d'origine, 7 dans l'atelier.
    expect(world.rooms.flatMap((r) => r.objects)).toHaveLength(19);
    expect(
      world.rooms
        .find((r) => r.key === 'atelier')
        ?.objects.map((o) => o.itemId)
        .sort(),
    ).toEqual(['art_chair', 'art_table', 'artwork_line', 'bookshelf', 'easel', 'flower_vase', 'paint_pots']);
    const inventory = await t.ctx.db.inventoryItem.findMany({ where: { userId: user.id }, orderBy: { itemId: 'asc' } });
    expect(inventory.map((i) => [i.itemId, i.quantity])).toEqual([
      ['manga_volume', 1],
      ['onigiri', 2],
    ]);
  });

  it('fait éclore le personnage avec son prénom et son pronom', async () => {
    const { character, cookies } = await hatched('Mochi', 'iel');
    expect(character).toMatchObject({ name: 'Mochi', status: 'alive' });
    expect(character.identity.pronoun).toBe('iel');
    expect(character.identity.bio.startsWith('Mochi ')).toBe(true);
    // Pour « iel », formes inclusives bien construites (aucun mot dupliqué, aucun point médian isolé).
    expect(character.identity.bio).not.toMatch(/·(\s|\.|$)|·\p{L}+ d’\p{L}+·/u);
    expect(character.activity.kind).toBe('greet_user');

    const memories = (await get('/api/character/memories', cookies)).json().memories;
    expect(memories.some((m: { kind: string; pinned: boolean }) => m.kind === 'milestone' && m.pinned)).toBe(true);
    const embeddings = await t.ctx.db.memoryEmbedding.count({ where: { memory: { characterId: character.id } } });
    expect(embeddings).toBe(memories.length);
  });

  it('refuse un prénom invalide et une seconde éclosion', async () => {
    const { cookies } = await registerUser(t.app);
    await send('POST', '/api/character/adopt', cookies);
    expect((await send('POST', '/api/character/hatch', cookies, { name: '<script>' })).statusCode).toBe(400);
    expect((await send('POST', '/api/character/hatch', cookies, { name: '' })).statusCode).toBe(400);
    expect((await send('POST', '/api/character/hatch', cookies, { name: 'Pâquerette' })).statusCode).toBe(200);
    expect((await send('POST', '/api/character/hatch', cookies, { name: 'Autre' })).statusCode).toBe(409);
  });

  it('exige une session', async () => {
    expect((await t.app.inject({ method: 'GET', url: '/api/character' })).statusCode).toBe(401);
  });
});

describe('Apparence', () => {
  it('un nouveau personnage est une petite sorcière : cheveux bleus, tenue violette, chapeau', async () => {
    const looks = await Promise.all([1, 2, 3].map(() => hatched()));
    for (const { character } of looks) {
      expect(character.appearance).toMatchObject({ accessory: 'witch_hat', outfitStyle: 'witch' });
      expect(WITCH_HAIR_COLORS).toContain(character.appearance.hairColor);
      expect(WITCH_OUTFIT_COLORS).toContain(character.appearance.outfitColor);
    }
  });

  it('se personnalise avec les valeurs du catalogue, et seulement elles', async () => {
    const { cookies, character } = await hatched();
    const ok = await send('PATCH', '/api/character/appearance', cookies, { outfitStyle: 'smock', accessory: 'beret', hairColor: '#F4B6C2' });
    expect(ok.statusCode).toBe(200);
    expect(ok.json().character.appearance).toEqual({ ...character.appearance, outfitStyle: 'smock', accessory: 'beret', hairColor: '#F4B6C2' });
    expect((await get('/api/character', cookies)).json().character.appearance.outfitStyle).toBe('smock');

    for (const bad of [{ hairColor: '#000000' }, { accessory: 'crown' }, { outfitStyle: 'armor' }, { name: 'Autre' }, {}]) {
      const res = await send('PATCH', '/api/character/appearance', cookies, bad);
      expect(res.statusCode, JSON.stringify(bad)).toBe(400);
    }
    // Rien n'a changé après les refus.
    expect((await get('/api/character', cookies)).json().character.appearance.accessory).toBe('beret');
  });

  it('exige une session et une origine autorisée', async () => {
    expect((await t.app.inject({ method: 'PATCH', url: '/api/character/appearance', payload: { accessory: 'none' } })).statusCode).toBe(401);
    const { cookies } = await hatched();
    const foreign = await t.app.inject({
      method: 'PATCH',
      url: '/api/character/appearance',
      cookies,
      payload: { accessory: 'none' },
      headers: { origin: 'https://evil.example' },
    });
    expect(foreign.statusCode).toBe(403);
  });
});

describe('Vie dans le temps et persistance', () => {
  it('vit pendant une absence, garde un historique et se souvient', async () => {
    t.clock.current = START;
    const { cookies, character } = await hatched('Hoshi');
    t.clock.advance(3 * 24 * HOUR);
    const after = (await get('/api/character', cookies)).json().character;
    expect(after.activity.id).not.toBe(character.activity.id);
    for (const value of Object.values(after.needs) as number[]) {
      expect(value).toBeGreaterThanOrEqual(0);
      expect(value).toBeLessThanOrEqual(100);
    }
    const done = await t.ctx.db.activity.count({ where: { characterId: character.id, status: 'done' } });
    expect(done).toBeGreaterThan(30);
    const active = await t.ctx.db.activity.count({ where: { characterId: character.id, status: 'active' } });
    expect(active).toBe(1);
    const memories = await t.ctx.db.memory.count({ where: { characterId: character.id, kind: 'activity' } });
    expect(memories).toBeGreaterThan(3);

    const profile = (await get('/api/character/profile', cookies)).json().profile;
    expect(profile.stats.activitiesDone).toBe(done);
    expect(profile.habits.length).toBeGreaterThan(0);
    expect(profile.temperament.length).toBeGreaterThan(10);
  });

  it('retrouve exactement le même personnage après un redémarrage du serveur', async () => {
    t.clock.current = START;
    const { cookies } = await hatched('Kumo');
    t.clock.advance(26 * HOUR);
    const before = (await get('/api/character', cookies)).json().character;

    // Nouveau serveur, nouvelle mémoire de processus, même base de données.
    const restarted = await createTestApp({ clockStart: t.clock.current });
    try {
      const after = (await restarted.app.inject({ method: 'GET', url: '/api/character', cookies })).json().character;
      expect({ ...after, serverTime: null }).toEqual({ ...before, serverTime: null });
    } finally {
      await restarted.cleanup();
    }
  });

  it('supporte des lectures simultanées sans conflit ni doublon', async () => {
    t.clock.current = START;
    const { cookies, character } = await hatched('Pomme');
    t.clock.advance(10 * HOUR);
    const results = await Promise.all(Array.from({ length: 6 }, () => get('/api/character', cookies)));
    expect(results.every((r) => r.statusCode === 200)).toBe(true);
    const ids = new Set(results.map((r) => r.json().character.activity.id));
    expect(ids.size).toBe(1);
    expect(await t.ctx.db.activity.count({ where: { characterId: character.id, status: 'active' } })).toBe(1);
  });

  it('rappelle les souvenirs pertinents sans renvoyer toute la mémoire', async () => {
    t.clock.current = START;
    const { character } = await hatched('Yuki');
    await t.ctx.memory.store(character.id, {
      type: 'semantic',
      kind: 'user_fact',
      content: "L'utilisateur adore les fraises et le thé vert.",
      importance: 0.7,
      occurredAt: new Date(START),
      dedupeKey: 'user:food',
    });
    await t.ctx.memory.store(character.id, {
      type: 'episodic',
      kind: 'activity',
      content: "J'ai observé les étoiles filantes au jardin.",
      importance: 0.5,
      occurredAt: new Date(START),
    });
    const recalled = await t.ctx.memory.recall(character.id, 'Tu aimes les fraises ?', { now: new Date(START), limit: 2 });
    expect(recalled[0]?.memory.content).toContain('fraises');
    expect(recalled.length).toBeLessThanOrEqual(2);

    // Déduplication : le même fait renforce le souvenir au lieu de le dupliquer.
    await t.ctx.memory.store(character.id, {
      type: 'semantic',
      kind: 'user_fact',
      content: "L'utilisateur adore les fraises.",
      importance: 0.6,
      occurredAt: new Date(START),
      dedupeKey: 'user:food',
    });
    expect(await t.ctx.db.memory.count({ where: { characterId: character.id, dedupeKey: 'user:food' } })).toBe(1);
  });

  it("n'expose pas les souvenirs d'un autre utilisateur", async () => {
    const owner = await hatched('Nori');
    const memory = await t.ctx.db.memory.findFirstOrThrow({ where: { characterId: owner.character.id } });
    const intruder = await hatched('Intrus');
    expect((await send('PATCH', `/api/character/memories/${memory.id}`, intruder.cookies, { pinned: false })).statusCode).toBe(404);
    expect((await send('DELETE', `/api/character/memories/${memory.id}`, intruder.cookies)).statusCode).toBe(404);
    expect((await t.ctx.db.memory.findUniqueOrThrow({ where: { id: memory.id } })).archived).toBe(false);
  });
});
