import { ITEMS, ROOMS, slotAccepts } from '@kokoro/shared';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { appraiseGift } from '../src/AI/EmotionEngine.ts';
import { TRAITS_BALANCED } from './support/fixtures.ts';
import { createTestApp, registerUser, type TestApp, WEB_ORIGIN } from './support/testApp.ts';

const MIN = 60_000;
const item = (id: string) => {
  const def = ITEMS[id];
  if (!def) throw new Error(`Objet inconnu du catalogue : ${id}`);
  return def;
};
/** 2026-06-01 10:00 à Paris : le personnage est éveillé. */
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

const get = (url: string, cookies: Record<string, string>) => t.app.inject({ method: 'GET', url, cookies });
const send = (method: 'POST' | 'PATCH', url: string, cookies: Record<string, string>, payload: object = {}) =>
  t.app.inject({ method, url, cookies, payload, headers: { origin: WEB_ORIGIN } });

async function hatched() {
  const session = await registerUser(t.app);
  await send('POST', '/api/character/adopt', session.cookies);
  const res = await send('POST', '/api/character/hatch', session.cookies, { name: 'Mochi', pronoun: 'elle' });
  return { ...session, characterId: res.json().character.id as string };
}

describe('Boutique et inventaire', () => {
  it('vend les objets débloqués et débite les étoiles sans jamais passer sous zéro', async () => {
    const { cookies } = await hatched();
    const shop = (await get('/api/shop', cookies)).json().items as { itemId: string; unlocked: boolean; price: number }[];
    expect(shop.every((i) => i.price > 0)).toBe(true);
    expect(shop.find((i) => i.itemId === 'telescope')?.unlocked).toBe(false);
    expect((await send('POST', '/api/shop/buy', cookies, { itemId: 'telescope' })).statusCode).toBe(403);

    const buy = await send('POST', '/api/shop/buy', cookies, { itemId: 'cat_poster', quantity: 2 });
    expect(buy.json().stars).toBe(40 - 2 * item('cat_poster').price);

    // Achats simultanés : le solde ne devient jamais négatif.
    const results = await Promise.all(Array.from({ length: 5 }, () => send('POST', '/api/shop/buy', cookies, { itemId: 'onigiri' })));
    const ok = results.filter((r) => r.statusCode === 200).length;
    expect(ok).toBe(Math.floor(20 / item('onigiri').price));
    expect(results.filter((r) => r.statusCode === 402)).toHaveLength(5 - ok);
    const inv = (await get('/api/inventory', cookies)).json();
    expect(inv.stars).toBeGreaterThanOrEqual(0);
    expect(inv.inventory.find((i: { itemId: string }) => i.itemId === 'onigiri').quantity).toBe(2 + ok);
  });
});

describe('Aménagement du monde', () => {
  it('pose, déplace, range et reprend un objet en respectant les emplacements', async () => {
    const { cookies } = await hatched();
    await send('POST', '/api/shop/buy', cookies, { itemId: 'cat_poster' });
    expect((await send('POST', '/api/world/place', cookies, { itemId: 'cat_poster', roomId: 'bedroom', slotId: 'b-floor3' })).statusCode).toBe(400);
    expect((await send('POST', '/api/world/place', cookies, { itemId: 'cat_poster', roomId: 'garden', slotId: null })).statusCode).toBe(400);
    const placed = await send('POST', '/api/world/place', cookies, { itemId: 'cat_poster', roomId: 'bedroom', slotId: 'b-wall1' });
    expect(placed.statusCode).toBe(200);
    const bedroom = placed.json().world.rooms.find((r: { id: string }) => r.id === 'bedroom');
    const poster = bedroom.objects.find((o: { itemId: string }) => o.itemId === 'cat_poster');
    expect(poster.slotId).toBe('b-wall1');
    expect(placed.json().inventory.some((i: { itemId: string }) => i.itemId === 'cat_poster')).toBe(false);

    // Plus d'exemplaire en inventaire.
    expect((await send('POST', '/api/world/place', cookies, { itemId: 'cat_poster', roomId: 'living', slotId: 'l-wall1' })).statusCode).toBe(409);

    const stored = await send('POST', '/api/world/move', cookies, { objectId: poster.id, roomId: 'bedroom', slotId: null });
    expect(
      stored
        .json()
        .world.rooms.find((r: { id: string }) => r.id === 'bedroom')
        .stored.map((o: { id: string }) => o.id),
    ).toContain(poster.id);
    const back = await send('POST', '/api/world/pickup', cookies, { objectId: poster.id });
    expect(back.json().inventory.find((i: { itemId: string }) => i.itemId === 'cat_poster').quantity).toBe(1);

    const bed = bedroom.objects.find((o: { itemId: string }) => o.itemId === 'bed');
    expect((await send('POST', '/api/world/move', cookies, { objectId: bed.id, roomId: 'bedroom', slotId: 'b-floor3' })).statusCode).toBe(409);
    const occupied = bedroom.objects.find((o: { itemId: string }) => o.itemId === 'sketchbook');
    const book = bedroom.objects.find((o: { itemId: string }) => o.itemId === 'picture_book');
    expect((await send('POST', '/api/world/move', cookies, { objectId: book.id, roomId: 'bedroom', slotId: occupied.slotId })).statusCode).toBe(409);
  });

  it('change la décoration parmi les thèmes autorisés', async () => {
    const { cookies } = await hatched();
    expect((await send('PATCH', '/api/world/rooms/bedroom', cookies, { wallpaper: 'sky' })).statusCode).toBe(400);
    const res = await send('PATCH', '/api/world/rooms/bedroom', cookies, { wallpaper: 'rose_hearts', floor: 'rose_carpet' });
    expect(res.json().world.rooms.find((r: { id: string }) => r.id === 'bedroom')).toMatchObject({
      id: 'bedroom',
      wallpaper: 'rose_hearts',
      floor: 'rose_carpet',
    });
  });
});

describe('Cadeaux et interactions', () => {
  it('un onigiri offert est mangé tout de suite et nourrit vraiment', async () => {
    const { cookies, characterId } = await hatched();
    t.clock.advance(5 * 60 * MIN);
    let before = (await get('/api/character', cookies)).json().character;
    // Un cadeau offert pendant une sieste attend le réveil : on offre l'onigiri à un personnage éveillé.
    for (let i = 0; i < 12 && ['nap', 'sleep'].includes(before.activity.kind); i++) {
      t.clock.advance(15 * MIN);
      before = (await get('/api/character', cookies)).json().character;
    }
    const res = await send('POST', '/api/character/gift', cookies, { itemId: 'onigiri' });
    expect(res.statusCode).toBe(200);
    const { character, bubble, inventory } = res.json();
    expect(bubble.source).toBe('script');
    expect(character.activity.kind).toBe('eat');
    const onigiri = await t.ctx.db.worldObject.findUniqueOrThrow({ where: { id: character.activity.objectId } });
    expect(onigiri.itemId).toBe('onigiri');
    expect(inventory.find((i: { itemId: string }) => i.itemId === 'onigiri').quantity).toBe(1);
    expect(character.relationship.affection).toBeGreaterThan(before.relationship.affection);

    t.clock.advance(40 * MIN);
    const fed = (await get('/api/character', cookies)).json().character;
    // Manger apporte bien plus que ce que la faim fait perdre en 40 minutes (≈ 5 points).
    expect(fed.needs.hunger).toBeGreaterThanOrEqual(Math.min(95, character.needs.hunger + 25));
    // Consommé : l'objet a disparu du monde.
    expect(await t.ctx.db.worldObject.count({ where: { id: onigiri.id } })).toBe(0);
    const memory = await t.ctx.db.memory.findFirst({ where: { characterId, kind: 'gift' } });
    expect(memory?.content).toContain('Onigiri');
  });

  it('un livre offert nourrit son intérêt pour la lecture et est lu', async () => {
    const { cookies } = await hatched();
    const before = (await get('/api/character', cookies)).json().character;
    const res = await send('POST', '/api/character/gift', cookies, { itemId: 'manga_volume' });
    const { character, world } = res.json();
    expect(character.interests.reading).toBeGreaterThan(before.interests.reading);
    if (res.json().bubble.expression !== 'thinking') expect(character.activity.kind).toBe('read');
    const gifted = world.rooms
      .flatMap((r: { objects: { gifted: boolean; itemId: string }[] }) => r.objects)
      .find((o: { itemId: string; gifted: boolean }) => o.itemId === 'manga_volume' && o.gifted);
    expect(gifted).toBeDefined();
    // Un cadeau appartient au personnage : on ne peut pas le reprendre.
    expect((await send('POST', '/api/world/pickup', cookies, { objectId: gifted.id })).statusCode).toBe(409);
  });

  it("la réaction dépend de la personnalité, et l'effet des cadeaux s'émousse", () => {
    const bunny = item('plush_bunny');
    const interests = { reading: 0.3, drawing: 0.3, nature: 0.3, music: 0.3, cooking: 0.3, games: 0.5, stars: 0.3 };
    const shy = appraiseGift(bunny, {
      traits: { ...TRAITS_BALANCED, shyness: 0.85, sociability: 0.3 },
      interests,
      familiarity: 5,
      alreadyOwned: 0,
      giftsToday: 0,
    });
    const outgoing = appraiseGift(bunny, {
      traits: { ...TRAITS_BALANCED, shyness: 0.2, sociability: 0.85 },
      interests,
      familiarity: 5,
      alreadyOwned: 0,
      giftsToday: 0,
    });
    expect(shy.category).toBe('shy');
    expect(outgoing.category).toBe('delighted');
    const tired = appraiseGift(bunny, { traits: TRAITS_BALANCED, interests, familiarity: 5, alreadyOwned: 2, giftsToday: 5 });
    expect(tired.affectionGain).toBeLessThan(outgoing.affectionGain / 2);
  });

  it('les caresses rapprochent, mais pas en boucle', async () => {
    const { cookies } = await hatched();
    const a = (await send('POST', '/api/character/interact', cookies, { kind: 'pat' })).json();
    const b = (await send('POST', '/api/character/interact', cookies, { kind: 'pat' })).json();
    expect(a.bubble.source).toBe('script');
    expect(b.character.relationship.affection).toBe(a.character.relationship.affection);
    t.clock.advance(5 * MIN);
    const c = (await send('POST', '/api/character/interact', cookies, { kind: 'pat' })).json();
    expect(c.character.relationship.affection).toBeGreaterThan(b.character.relationship.affection);
  });

  it('accepte ou refuse une activité proposée selon son état', async () => {
    const { cookies } = await hatched();
    const res = (await send('POST', '/api/character/interact', cookies, { kind: 'suggest', activity: 'draw' })).json();
    if (res.bubble.reaction === 'joy' || res.bubble.expression === 'content') expect(res.character.activity.kind).toBe('draw');
    else expect(res.character.activity.kind).not.toBe('draw');

    // La nuit, on ne réveille pas quelqu'un pour aller jouer.
    t.clock.current = Date.parse('2026-06-02T01:30:00Z');
    const night = (await get('/api/character', cookies)).json().character;
    expect(night.activity.kind).toBe('sleep');
    const refused = (await send('POST', '/api/character/interact', cookies, { kind: 'suggest', activity: 'play' })).json();
    expect(refused.character.activity.kind).toBe('sleep');
    expect(refused.bubble.expression).toBe('asleep');
  });

  it('propose une activité avec un objet précis touché dans la scène', async () => {
    const { cookies } = await hatched();
    const bedroom = (await get('/api/world', cookies)).json().world.rooms.find((r: { id: string }) => r.id === 'bedroom');
    const book = bedroom.objects.find((o: { itemId: string }) => o.itemId === 'picture_book');
    const sketchbook = bedroom.objects.find((o: { itemId: string }) => o.itemId === 'sketchbook');

    // Un second livre, dans une autre pièce : c'est bien celui qu'on a touché qui doit être lu.
    const living = (await get('/api/world', cookies)).json().world.rooms.find((r: { id: string }) => r.id === 'living');
    const taken = new Set(living.objects.map((o: { slotId: string }) => o.slotId));
    const slot = ROOMS.living.slots.find((s) => !taken.has(s.id) && slotAccepts(s, item('manga_volume'), 'living'));
    const placed = (await send('POST', '/api/world/place', cookies, { itemId: 'manga_volume', roomId: 'living', slotId: slot?.id })).json();
    const manga = placed.world.rooms.find((r: { id: string }) => r.id === 'living').objects.find((o: { itemId: string }) => o.itemId === 'manga_volume');
    let accepted = null;
    for (let attempt = 0; attempt < 8 && !accepted; attempt++) {
      const res = (await send('POST', '/api/character/interact', cookies, { kind: 'suggest', activity: 'read', objectId: manga.id })).json();
      if (res.character.activity.kind === 'read') accepted = res.character.activity;
      t.clock.advance(20 * MIN);
    }
    expect(accepted?.objectId).toBe(manga.id);
    expect(accepted?.roomId).toBe('living');
    expect(book).toBeDefined();

    // L'objet doit exister et permettre l'activité : pas de refus « pas envie » trompeur.
    expect((await send('POST', '/api/character/interact', cookies, { kind: 'suggest', activity: 'read', objectId: sketchbook.id })).statusCode).toBe(400);
    expect((await send('POST', '/api/character/interact', cookies, { kind: 'suggest', activity: 'read', objectId: 'nope' })).statusCode).toBe(400);
  });

  it('valide les entrées des interactions', async () => {
    const { cookies } = await hatched();
    expect((await send('POST', '/api/character/interact', cookies, { kind: 'hack' })).statusCode).toBe(400);
    expect((await send('POST', '/api/character/gift', cookies, { itemId: 'telescope' })).statusCode).toBe(409);
    expect((await send('POST', '/api/character/gift', cookies, { itemId: 'nope' })).statusCode).toBe(404);
  });
});
