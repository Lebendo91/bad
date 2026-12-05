import { HashingEmbeddingProvider } from './AI/EmbeddingProvider.ts';
import { GroqProvider } from './AI/GroqProvider.ts';
import { PrismaUsageRecorder } from './AI/PrismaUsageRecorder.ts';
import { buildApp } from './app.ts';
import { loadConfig } from './config.ts';
import type { AppContext } from './context.ts';
import { createDb } from './db.ts';
import { scaledClock } from './lib/clock.ts';
import { AuthService } from './services/AuthService.ts';

const config = loadConfig();
const db = createDb(config.databaseUrl);

const logger =
  config.env === 'development'
    ? { level: 'info', transport: { target: 'pino-pretty', options: { translateTime: 'HH:MM:ss', ignore: 'pid,hostname' } } }
    : { level: config.env === 'test' ? 'warn' : 'info' };

// Journal minimal pour les modules hors requête (fournisseur IA) avant la création de Fastify.
const bootLog = {
  warn: (obj: object, msg: string) => app.log.warn(obj, msg),
  info: (obj: object, msg: string) => app.log.info(obj, msg),
};

const ctx: AppContext = {
  config,
  db,
  clock: scaledClock(config.timeScale),
  ai: new GroqProvider(config.ai, new PrismaUsageRecorder(db), bootLog),
  embeddings: new HashingEmbeddingProvider(),
  auth: new AuthService(db),
  limits: { globalPerMinute: 600, authPerMinute: 10 },
};

const app = await buildApp(ctx, { logger });

if (!ctx.ai.configured) {
  app.log.warn('GROQ_API_KEY absente : KOKORO démarre en mode sans IA (comportements scriptés, signalés comme tels dans l’interface).');
} else {
  void ctx.ai.verifyModels();
}
if (config.timeScale !== 1) app.log.warn({ timeScale: config.timeScale }, 'Temps simulé accéléré (développement uniquement)');

const shutdown = async (signal: string) => {
  app.log.info({ signal }, 'Arrêt en cours');
  await app.close();
  await db.$disconnect();
  process.exit(0);
};
process.on('SIGINT', () => void shutdown('SIGINT'));
process.on('SIGTERM', () => void shutdown('SIGTERM'));

await app.listen({ port: config.port, host: config.host });
