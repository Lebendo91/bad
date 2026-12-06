import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { AiUnavailableError, GroqProvider, type UsageEntry, type UsageRecorder } from '../src/AI/GroqProvider.ts';
import type { AiConfig } from '../src/config.ts';
import { MockGroqServer } from './support/mockGroqServer.ts';

class MemoryUsage implements UsageRecorder {
  entries: UsageEntry[] = [];
  async record(entry: UsageEntry) {
    this.entries.push(entry);
  }
  async tokensToday(userId: string) {
    return this.entries.filter((e) => e.userId === userId).reduce((s, e) => s + e.promptTokens + e.completionTokens, 0);
  }
}

const silent = { warn: () => {}, info: () => {} };
const mock = new MockGroqServer();
let baseUrl = '';

const config = (overrides: Partial<AiConfig> = {}): AiConfig => ({
  apiKey: 'test-key-not-real',
  chatModel: 'mock-chat',
  fastModel: 'mock-fast',
  baseUrl,
  timeoutMs: 2000,
  maxRetries: 2,
  requestsPerMinute: 50,
  dailyTokenBudget: 0,
  ...overrides,
});

const req = (overrides = {}) => ({
  userId: 'u1',
  purpose: 'test',
  model: 'chat' as const,
  messages: [{ role: 'user' as const, content: 'Coucou' }],
  maxTokens: 50,
  ...overrides,
});
const noSleep = async () => {};

beforeAll(async () => {
  baseUrl = await mock.start();
});
afterAll(async () => {
  await mock.stop();
});
beforeEach(() => mock.reset());

describe('GroqProvider', () => {
  it("refuse proprement quand aucune clé n'est configurée", async () => {
    const provider = new GroqProvider(config({ apiKey: undefined }), new MemoryUsage(), silent);
    expect(provider.configured).toBe(false);
    await expect(provider.complete(req())).rejects.toMatchObject({ reason: 'not_configured' });
  });

  it('utilise les modèles de la configuration (aucun nom codé en dur)', async () => {
    const provider = new GroqProvider(config({ chatModel: 'mon-modele-a', fastModel: 'mon-modele-b' }), new MemoryUsage(), silent);
    await provider.complete(req());
    await provider.complete(req({ model: 'fast' }));
    expect(mock.requests.map((r) => r.model)).toEqual(['mon-modele-a', 'mon-modele-b']);
  });

  it('renvoie le texte et enregistre la consommation de tokens', async () => {
    const usage = new MemoryUsage();
    mock.queue.push({ kind: 'text', text: 'Coucouuu !' });
    const out = await new GroqProvider(config(), usage, silent).complete(req());
    expect(out.text).toBe('Coucouuu !');
    expect(out.promptTokens).toBeGreaterThan(0);
    expect(usage.entries[0]).toMatchObject({ ok: true, purpose: 'test', model: 'mock-chat' });
  });

  it('diffuse la réponse en streaming morceau par morceau', async () => {
    mock.queue.push({ kind: 'text', text: 'Je dessinais dans ma chambre ! Tu veux voir ?' });
    const deltas: string[] = [];
    const out = await new GroqProvider(config(), new MemoryUsage(), silent).stream(req(), (d) => deltas.push(d));
    expect(deltas.length).toBeGreaterThan(3);
    expect(deltas.join('')).toBe('Je dessinais dans ma chambre ! Tu veux voir ?');
    expect(out.completionTokens).toBeGreaterThan(0);
  });

  it('réessaie après un 429 en respectant retry-after', async () => {
    const waits: number[] = [];
    mock.queue.push({ kind: 'error', status: 429, headers: { 'retry-after': '2' } }, { kind: 'text', text: 'ok' });
    const provider = new GroqProvider(config(), new MemoryUsage(), silent, undefined, async (ms) => {
      waits.push(ms);
    });
    const out = await provider.complete(req());
    expect(out.text).toBe('ok');
    expect(waits).toEqual([2000]);
  });

  it('réessaie sur erreur 5xx puis abandonne au-delà du maximum', async () => {
    mock.queue.push({ kind: 'error', status: 503 }, { kind: 'error', status: 502 }, { kind: 'error', status: 500 });
    const provider = new GroqProvider(config({ maxRetries: 2 }), new MemoryUsage(), silent, undefined, noSleep);
    await expect(provider.complete(req())).rejects.toMatchObject({ reason: 'upstream' });
    expect(mock.requests.length).toBe(3);
  });

  it("ne réessaie pas une clé refusée et signale l'état dégradé", async () => {
    mock.queue.push({ kind: 'error', status: 401 });
    const provider = new GroqProvider(config(), new MemoryUsage(), silent, undefined, noSleep);
    await expect(provider.complete(req())).rejects.toMatchObject({ reason: 'auth' });
    expect(mock.requests.length).toBe(1);
    expect(provider.status().degraded).toBe(true);
  });

  it('applique un timeout', async () => {
    mock.queue.push({ kind: 'hang' }, { kind: 'hang' });
    const provider = new GroqProvider(config({ timeoutMs: 300, maxRetries: 1 }), new MemoryUsage(), silent, undefined, noSleep);
    await expect(provider.complete(req())).rejects.toMatchObject({ reason: 'timeout' });
  });

  it('ouvre le disjoncteur après des échecs répétés', async () => {
    const provider = new GroqProvider(config({ maxRetries: 0 }), new MemoryUsage(), silent, undefined, noSleep);
    for (let i = 0; i < 5; i++) {
      mock.queue.push({ kind: 'error', status: 500 });
      await expect(provider.complete(req())).rejects.toBeInstanceOf(AiUnavailableError);
    }
    await expect(provider.complete(req())).rejects.toMatchObject({ reason: 'circuit_open' });
    expect(mock.requests.length).toBe(5);
  });

  it('limite le nombre de requêtes par minute et par utilisateur', async () => {
    const provider = new GroqProvider(config({ requestsPerMinute: 2 }), new MemoryUsage(), silent);
    await provider.complete(req());
    await provider.complete(req());
    await expect(provider.complete(req())).rejects.toMatchObject({ reason: 'rate_limited' });
    await expect(provider.complete(req({ userId: 'u2' }))).resolves.toBeDefined();
  });

  it('respecte le budget quotidien de tokens', async () => {
    const usage = new MemoryUsage();
    usage.entries.push({ userId: 'u1', purpose: 'x', model: 'm', promptTokens: 900, completionTokens: 200, latencyMs: 1, ok: true });
    const provider = new GroqProvider(config({ dailyTokenBudget: 1000 }), usage, silent);
    await expect(provider.complete(req())).rejects.toMatchObject({ reason: 'budget_exceeded' });
  });

  it('demande le mode JSON quand nécessaire', async () => {
    const provider = new GroqProvider(config(), new MemoryUsage(), silent);
    const out = await provider.complete(req({ json: true, model: 'fast' }));
    expect(mock.requests[0]?.response_format).toEqual({ type: 'json_object' });
    expect(JSON.parse(out.text)).toHaveProperty('user_facts');
  });
});
