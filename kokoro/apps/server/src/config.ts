import { z } from 'zod';

const optionalString = z
  .string()
  .optional()
  .transform((v) => (v && v.trim().length > 0 ? v.trim() : undefined));

const EnvSchema = z.object({
  NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
  PORT: z.coerce.number().int().positive().default(8787),
  HOST: z.string().default('0.0.0.0'),
  DATABASE_URL: z.string().min(1, 'DATABASE_URL est obligatoire'),
  WEB_ORIGIN: z.string().default('http://localhost:5173'),
  COOKIE_SECRET: z.string().min(16, 'COOKIE_SECRET doit contenir au moins 16 caractères'),
  SIM_TIME_SCALE: z.coerce.number().positive().max(10_000).default(1),
  WEB_DIST_DIR: optionalString,

  GROQ_API_KEY: optionalString,
  GROQ_CHAT_MODEL: optionalString,
  GROQ_FAST_MODEL: optionalString,
  GROQ_BASE_URL: z.string().url().default('https://api.groq.com'),
  GROQ_TIMEOUT_MS: z.coerce.number().int().positive().default(20_000),
  GROQ_MAX_RETRIES: z.coerce.number().int().min(0).max(6).default(3),
  AI_REQUESTS_PER_MINUTE: z.coerce.number().int().positive().default(20),
  AI_DAILY_TOKEN_BUDGET: z.coerce.number().int().min(0).default(200_000),
});

export interface AiConfig {
  apiKey: string | undefined;
  chatModel: string | undefined;
  fastModel: string | undefined;
  baseUrl: string;
  timeoutMs: number;
  maxRetries: number;
  requestsPerMinute: number;
  dailyTokenBudget: number;
}

export interface AppConfig {
  env: 'development' | 'test' | 'production';
  port: number;
  host: string;
  databaseUrl: string;
  webOrigin: string;
  cookieSecret: string;
  timeScale: number;
  webDistDir: string | undefined;
  ai: AiConfig;
}

export function loadConfig(source: NodeJS.ProcessEnv = process.env): AppConfig {
  const parsed = EnvSchema.safeParse(source);
  if (!parsed.success) {
    const issues = parsed.error.issues.map((i) => `${i.path.join('.')}: ${i.message}`).join('; ');
    throw new Error(`Configuration invalide : ${issues}`);
  }
  const e = parsed.data;
  if (e.GROQ_API_KEY && (!e.GROQ_CHAT_MODEL || !e.GROQ_FAST_MODEL)) {
    // Les noms de modèles ne sont jamais codés en dur : ils doivent venir de l'environnement.
    throw new Error('GROQ_API_KEY est défini : GROQ_CHAT_MODEL et GROQ_FAST_MODEL sont alors obligatoires.');
  }
  return {
    env: e.NODE_ENV,
    port: e.PORT,
    host: e.HOST,
    databaseUrl: e.DATABASE_URL,
    webOrigin: e.WEB_ORIGIN,
    cookieSecret: e.COOKIE_SECRET,
    timeScale: e.SIM_TIME_SCALE,
    webDistDir: e.WEB_DIST_DIR,
    ai: {
      apiKey: e.GROQ_API_KEY,
      chatModel: e.GROQ_CHAT_MODEL,
      fastModel: e.GROQ_FAST_MODEL,
      baseUrl: e.GROQ_BASE_URL,
      timeoutMs: e.GROQ_TIMEOUT_MS,
      maxRetries: e.GROQ_MAX_RETRIES,
      requestsPerMinute: e.AI_REQUESTS_PER_MINUTE,
      dailyTokenBudget: e.AI_DAILY_TOKEN_BUDGET,
    },
  };
}
