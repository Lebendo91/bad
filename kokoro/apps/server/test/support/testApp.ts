import { randomUUID } from 'node:crypto';
import type { FastifyInstance, LightMyRequestResponse } from 'fastify';
import { HashingEmbeddingProvider } from '../../src/AI/EmbeddingProvider.ts';
import { GroqProvider, type UsageEntry, type UsageRecorder } from '../../src/AI/GroqProvider.ts';
import { buildApp } from '../../src/app.ts';
import type { AiConfig, AppConfig } from '../../src/config.ts';
import type { AppContext } from '../../src/context.ts';
import { createDb, type Db } from '../../src/db.ts';
import type { Clock } from '../../src/lib/clock.ts';
import { AuthService } from '../../src/services/AuthService.ts';

const TEST_DB = process.env.TEST_DATABASE_URL ?? 'postgresql://kokoro:kokoro_dev@localhost:5432/kokoro_test';

/** Garde-fou : les tests n'écrivent jamais ailleurs que dans une base dédiée `*_test`. */
function assertTestDatabase(url: string): void {
  const name = new URL(url).pathname.slice(1);
  if (!name.endsWith('_test')) throw new Error(`Base de test refusée (« ${name} ») : son nom doit se terminer par _test.`);
}

let sharedDb: Db | null = null;
export function testDb(): Db {
  assertTestDatabase(TEST_DB);
  sharedDb ??= createDb(TEST_DB);
  return sharedDb;
}

export class MemoryUsage implements UsageRecorder {
  entries: UsageEntry[] = [];
  async record(entry: UsageEntry) {
    this.entries.push(entry);
  }
  async tokensToday(userId: string) {
    return this.entries.filter((e) => e.userId === userId).reduce((s, e) => s + e.promptTokens + e.completionTokens, 0);
  }
}

export class ManualClock implements Clock {
  constructor(public current: number) {}
  now() {
    return this.current;
  }
  advance(ms: number) {
    this.current += ms;
  }
}

export interface TestApp {
  app: FastifyInstance;
  ctx: AppContext;
  clock: ManualClock;
  /** Utilisateurs créés pendant les tests : supprimés (avec leurs données, en cascade) à la fin. */
  cleanup(): Promise<void>;
}

export const WEB_ORIGIN = 'http://localhost:5173';

export async function createTestApp(options: { ai?: Partial<AiConfig>; clockStart?: number } = {}): Promise<TestApp> {
  const db = testDb();
  const ai: AiConfig = {
    apiKey: undefined,
    chatModel: undefined,
    fastModel: undefined,
    baseUrl: 'http://127.0.0.1:1',
    timeoutMs: 2000,
    maxRetries: 1,
    requestsPerMinute: 100,
    dailyTokenBudget: 0,
    ...options.ai,
  };
  const config: AppConfig = {
    env: 'test',
    port: 0,
    host: '127.0.0.1',
    databaseUrl: TEST_DB,
    webOrigin: WEB_ORIGIN,
    cookieSecret: 'test-cookie-secret-not-for-production',
    timeScale: 1,
    webDistDir: undefined,
    ai,
  };
  const clock = new ManualClock(options.clockStart ?? Date.now());
  const silent = { warn: () => {}, info: () => {} };
  const ctx: AppContext = {
    config,
    db,
    clock,
    ai: new GroqProvider(ai, new MemoryUsage(), silent, undefined, async () => {}),
    embeddings: new HashingEmbeddingProvider(),
    auth: new AuthService(db),
    limits: { globalPerMinute: 10_000, authPerMinute: 1_000 },
  };
  const app = await buildApp(ctx);
  const emails: string[] = [];
  const originalRegister = ctx.auth.register.bind(ctx.auth);
  ctx.auth.register = async (input) => {
    emails.push(input.email.trim().toLowerCase());
    return originalRegister(input);
  };
  return {
    app,
    ctx,
    clock,
    async cleanup() {
      await app.close();
      if (emails.length > 0) await db.user.deleteMany({ where: { email: { in: emails } } });
    },
  };
}

export function uniqueEmail(prefix = 'test'): string {
  return `${prefix}-${randomUUID().slice(0, 8)}@example.test`;
}

/** Extrait le cookie de session signé d'une réponse, à renvoyer tel quel. */
export function sessionCookie(res: LightMyRequestResponse): Record<string, string> {
  const cookie = res.cookies.find((c) => c.name === 'kokoro_session');
  if (!cookie) throw new Error('Cookie de session absent');
  return { kokoro_session: cookie.value };
}

export async function registerUser(app: FastifyInstance, overrides: { email?: string; password?: string; displayName?: string; timezone?: string } = {}) {
  const res = await app.inject({
    method: 'POST',
    url: '/api/auth/register',
    headers: { origin: WEB_ORIGIN },
    payload: { email: overrides.email ?? uniqueEmail(), password: overrides.password ?? 'mot-de-passe-solide', displayName: overrides.displayName ?? 'Testeur', timezone: overrides.timezone ?? 'Europe/Paris' },
  });
  if (res.statusCode !== 201) throw new Error(`Inscription impossible : ${res.statusCode} ${res.body}`);
  return { cookies: sessionCookie(res), user: res.json().user as { id: string; email: string } };
}
