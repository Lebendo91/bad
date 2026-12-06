import { getItem } from '@kokoro/shared';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { ExpressionStream } from '../src/AI/ConversationEngine.ts';
import { applyIntent, parseIntentTag, possibleActions } from '../src/simulation/intents.ts';
import { interrupt } from '../src/simulation/SimulationEngine.ts';
import { makeState, T0 } from './support/fixtures.ts';
import { MockGroqServer } from './support/mockGroqServer.ts';
import { createTestApp, registerUser, type TestApp, WEB_ORIGIN } from './support/testApp.ts';

/** 2026-06-01 23:30 à Paris. */
const NIGHT = Date.parse('2026-06-01T21:30:00Z');

describe('Intentions (règles)', () => {
  it("lit une balise d'intention et refuse ce qui n'existe pas", () => {
    expect(parseIntentTag('<act:draw:easel>')).toEqual({ kind: 'draw', itemId: 'easel' });
    expect(parseIntentTag('<act:explore>')).toEqual({ kind: 'explore', itemId: null });
    expect(parseIntentTag('<act:fly>')).toBeNull();
    expect(parseIntentTag('<act:draw:spaceship>')).toBeNull();
    expect(parseIntentTag('<act:draw:easel:extra>')).toBeNull();
  });

  it('retire la balise du texte diffusé, même coupée entre deux morceaux', () => {
    const filter = new ExpressionStream();
    const out = ['<expr:joy', 'ful> Oh oui, ', "j'y vais ! <ac", 't:draw:eas', 'el>'].map((c) => filter.push(c)).join('') + filter.flush();
    expect(out).toBe(" Oh oui, j'y vais ! ");
    expect(filter.expression).toBe('joyful');
    expect(filter.intent).toEqual({ kind: 'draw', itemId: 'easel' });

    const unknown = new ExpressionStream();
    expect(unknown.push('Bien sûr <act:teleport:moon> !') + unknown.flush()).toBe('Bien sûr  !');
    expect(unknown.intent).toBeNull();
    expect(unknown.invalidIntent).toBe(true);
    // Un « < » ordinaire reste du texte.
    const plain = new ExpressionStream();
    expect(plain.push('Je t’aime <3 vraiment') + plain.flush()).toBe('Je t’aime <3 vraiment');
  });

  it("propose les objets réellement utilisables, un par sorte d'objet", () => {
    const state = makeState();
    const actions = possibleActions(state, T0);
    expect(actions).toContainEqual(expect.objectContaining({ kind: 'draw', itemId: 'easel', roomId: 'atelier' }));
    expect(actions).toContainEqual(expect.objectContaining({ kind: 'read', itemId: 'bookshelf' }));
    const keys = actions.map((a) => `${a.kind}:${a.itemId}`);
    expect(new Set(keys).size).toBe(keys.length);
    expect(actions.some((a) => a.kind === 'idle' || a.kind === 'greet_user')).toBe(false);
    // En pleine journée, en forme : pas de grand sommeil.
    expect(actions.some((a) => a.kind === 'sleep')).toBe(false);

    // Un objet épuisé ne se propose plus.
    const eatable = state.objects.filter((o) => getItem(o.itemId).affords.includes('eat'));
    expect(eatable.length).toBeGreaterThan(0);
    const emptied = makeState({ objects: state.objects.map((o) => (eatable.includes(o) ? { ...o, usesLeft: 0 } : o)) });
    expect(possibleActions(emptied, T0).some((a) => a.kind === 'eat')).toBe(false);
  });

  it('la nuit : dormir ou regarder les étoiles ; endormi : rien', () => {
    const base = makeState({ lastSimulatedAt: NIGHT, anchorAt: NIGHT });
    expect(new Set(possibleActions(base, NIGHT).map((a) => a.kind))).toEqual(new Set(['sleep']));
    // Avec une lunette (cadeau), observer les étoiles devient possible.
    const telescope = { id: 'obj-telescope', itemId: 'telescope', roomId: 'garden' as const, slotId: null, usesLeft: null, timesUsed: 0, giftedAt: null };
    const night = possibleActions(makeState({ lastSimulatedAt: NIGHT, anchorAt: NIGHT, objects: [...base.objects, telescope] }), NIGHT);
    expect(new Set(night.map((a) => a.kind))).toEqual(new Set(['sleep', 'stargaze']));
    const { state: asleep } = interrupt(makeState(), T0, { kind: 'nap', objectId: null });
    expect(possibleActions(asleep, asleep.activity.startedAt + 60_000)).toEqual([]);
  });

  it('exécute une intention faisable, et seulement celle-là', () => {
    const state = makeState();
    const done = applyIntent(state, T0 + 1000, { kind: 'draw', itemId: 'easel' });
    expect(done.executed).toBe(true);
    expect(done.state.activity.kind).toBe('draw');
    expect(done.state.objects.find((o) => o.id === done.state.activity.objectId)?.itemId).toBe('easel');

    const refused = applyIntent(state, T0 + 1000, { kind: 'sleep', itemId: 'bed' });
    expect(refused.executed).toBe(false);
    expect(refused.state).toBe(state);
    expect(refused.events).toEqual([]);

    // Déjà en train de dessiner au chevalet : rien n'est relancé (la toile en cours est préservée).
    const again = applyIntent(done.state, done.state.activity.startedAt + 60_000, { kind: 'draw', itemId: 'easel' });
    expect(again).toMatchObject({ executed: true, events: [] });
    expect(again.state).toBe(done.state);
  });
});

describe('Intentions dans la conversation (faux serveur Groq local)', () => {
  const START = Date.parse('2026-06-01T08:00:00Z'); // 10:00 à Paris
  const mock = new MockGroqServer();
  let t: TestApp;

  beforeAll(async () => {
    const baseUrl = await mock.start();
    t = await createTestApp({ clockStart: START, ai: { apiKey: 'test-key-not-real', chatModel: 'mock-chat', fastModel: 'mock-fast', baseUrl, maxRetries: 0 } });
  });
  afterAll(async () => {
    await t.cleanup();
    await mock.stop();
  });
  beforeEach(() => {
    mock.reset();
    t.clock.current = START;
  });

  async function hatched() {
    const session = await registerUser(t.app, { displayName: 'Lina' });
    const post = (url: string, payload: object) => t.app.inject({ method: 'POST', url, cookies: session.cookies, payload, headers: { origin: WEB_ORIGIN } });
    await post('/api/character/adopt', {});
    const hatch = await post('/api/character/hatch', { name: 'Mochi', pronoun: 'elle' });
    const chat = async (text: string) => {
      const res = await post('/api/chat', { text });
      const events = res.body
        .split('\n\n')
        .filter((b) => b.trim())
        .map((b) => ({ event: /^event: (.+)$/m.exec(b)?.[1], data: JSON.parse(/^data: (.+)$/m.exec(b)?.[1] ?? '{}') }));
      const deltas = events
        .filter((e) => e.event === 'delta')
        .map((e) => e.data.text)
        .join('');
      return { deltas, done: events.find((e) => e.event === 'done')?.data };
    };
    return { chat, characterId: hatch.json().character.id as string };
  }

  it("le modèle connaît sa position et les actions possibles, et l'intention est réellement lancée", async () => {
    const { chat, characterId } = await hatched();
    t.clock.current = START + 5 * 60_000;
    mock.queue.push({ kind: 'text', text: "<expr:joyful> Oh oui ! J'y vais tout de suite ! <act:draw:easel>" });
    const { deltas, done } = await chat('Tu veux aller peindre au chevalet ?');

    const system = mock.requests.find((r) => r.stream)?.messages[0]?.content ?? '';
    expect(system).toContain('## Autour de toi');
    expect(system).toContain('<act:draw:easel>');
    expect(system).toContain("Ne dis jamais qu'une action est faite");

    expect(deltas).not.toContain('<act');
    expect(done.reply.content).toBe("Oh oui ! J'y vais tout de suite !");
    expect(done.action).toEqual({ kind: 'draw', itemId: 'easel', executed: true });
    expect(done.character.activity.kind).toBe('draw');
    // L'état enregistré est bien celui de l'action lancée (pas seulement la réponse).
    const active = await t.ctx.db.activity.findFirst({ where: { characterId, status: 'active' }, orderBy: { startedAt: 'desc' } });
    expect(active?.kind).toBe('draw');
  });

  it("une intention impossible n'est pas lancée, et la réponse le dit", async () => {
    const { chat, characterId } = await hatched();
    mock.queue.push({ kind: 'text', text: '<expr:sleepy> Bonne nuit… <act:sleep:bed>' });
    const { done } = await chat('Va dormir !');
    expect(done.action).toEqual({ kind: 'sleep', itemId: 'bed', executed: false });
    expect(done.character.activity.kind).not.toBe('sleep');
    expect(await t.ctx.db.activity.count({ where: { characterId, kind: 'sleep' } })).toBe(0);
  });

  it('une balise inconnue est ignorée, et une réponse sans balise ne lance rien', async () => {
    const { chat } = await hatched();
    mock.queue.push({ kind: 'text', text: '<expr:happy> Je vole ! <act:fly>' });
    const first = await chat('Tu sais voler ?');
    expect(first.done.reply.content).toBe('Je vole !');
    expect(first.done.action).toBeNull();

    mock.queue.push({ kind: 'text', text: '<expr:happy> Coucou toi !' });
    const second = await chat('Coucou');
    expect(second.done.action).toBeNull();
  });

  it('sans IA, aucune action', async () => {
    const offline = await createTestApp({ clockStart: START });
    try {
      const session = await registerUser(offline.app, { displayName: 'Lina' });
      const post = (url: string, payload: object) =>
        offline.app.inject({ method: 'POST', url, cookies: session.cookies, payload, headers: { origin: WEB_ORIGIN } });
      await post('/api/character/adopt', {});
      await post('/api/character/hatch', { name: 'Mochi', pronoun: 'elle' });
      const res = await post('/api/chat', { text: 'Va dessiner <act:draw:easel>' });
      const done = JSON.parse(/event: done\ndata: (.+)/.exec(res.body)?.[1] ?? '{}');
      expect(done.action).toBeNull();
      expect(done.reply.source).toBe('script');
    } finally {
      await offline.cleanup();
    }
  });
});
