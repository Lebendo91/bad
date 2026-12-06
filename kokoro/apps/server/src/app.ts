import { existsSync } from 'node:fs';
import { resolve } from 'node:path';
import cookie from '@fastify/cookie';
import helmet from '@fastify/helmet';
import rateLimit from '@fastify/rate-limit';
import fastifyStatic from '@fastify/static';
import Fastify, { type FastifyInstance, type FastifyServerOptions } from 'fastify';
import type { AppContext } from './context.ts';
import { errorHandler, HttpError } from './http/errors.ts';
import { authRoutes } from './http/routes/auth.ts';
import { characterRoutes } from './http/routes/character.ts';
import { chatRoutes } from './http/routes/chat.ts';
import { lifeRoutes } from './http/routes/life.ts';
import { worldRoutes } from './http/routes/world.ts';
import { readSessionToken } from './http/session.ts';

const MUTATING = new Set(['POST', 'PUT', 'PATCH', 'DELETE']);

export async function buildApp(ctx: AppContext, options: { logger?: FastifyServerOptions['logger'] } = {}): Promise<FastifyInstance> {
  const app = Fastify({
    logger: options.logger ?? false,
    trustProxy: ctx.config.env === 'production',
    bodyLimit: 64 * 1024,
  });

  await app.register(helmet, {
    contentSecurityPolicy: {
      directives: {
        defaultSrc: ["'self'"],
        imgSrc: ["'self'", 'data:', 'blob:'],
        styleSrc: ["'self'", "'unsafe-inline'"],
        connectSrc: ["'self'", 'ws:', 'wss:'],
        fontSrc: ["'self'", 'data:'],
        workerSrc: ["'self'", 'blob:'],
      },
    },
  });
  await app.register(cookie, { secret: ctx.config.cookieSecret });
  await app.register(rateLimit, { global: true, max: ctx.limits.globalPerMinute, timeWindow: '1 minute' });

  app.decorateRequest('user', null);
  app.decorateRequest('sessionToken', null);

  // Défense CSRF en profondeur (en plus des cookies SameSite=Lax) : une requête qui modifie
  // l'état doit venir de l'origine de l'application.
  app.addHook('onRequest', async (request) => {
    if (!MUTATING.has(request.method) || !request.url.startsWith('/api/')) return;
    const origin = request.headers.origin;
    if (origin && origin !== ctx.config.webOrigin) throw new HttpError(403, 'bad_origin', 'Origine non autorisée.');
  });

  app.addHook('preHandler', async (request) => {
    if (!request.url.startsWith('/api/')) return;
    const token = readSessionToken(request);
    if (!token) return;
    request.sessionToken = token;
    request.user = await ctx.auth.authenticate(token);
  });

  app.setErrorHandler(errorHandler);

  app.get('/api/health', async () => {
    let database = false;
    try {
      await ctx.db.$queryRaw`SELECT 1`;
      database = true;
    } catch {
      database = false;
    }
    return { ok: database, database, ai: ctx.ai.status() };
  });

  app.get('/api/ai/status', async () => ctx.ai.status());

  await authRoutes(app, ctx);
  await characterRoutes(app, ctx);
  await worldRoutes(app, ctx);
  await chatRoutes(app, ctx);
  await lifeRoutes(app, ctx);

  await serveWebApp(app, ctx);
  return app;
}

/** En production, le serveur sert aussi l'application web compilée (une seule origine). */
async function serveWebApp(app: FastifyInstance, ctx: AppContext): Promise<void> {
  const dir = ctx.config.webDistDir ? resolve(ctx.config.webDistDir) : null;
  if (!dir || !existsSync(resolve(dir, 'index.html'))) {
    app.setNotFoundHandler((_request, reply) => reply.status(404).send({ error: 'not_found', message: 'Introuvable.' }));
    return;
  }
  await app.register(fastifyStatic, { root: dir, wildcard: false });
  app.setNotFoundHandler((request, reply) => {
    if (request.method === 'GET' && !request.url.startsWith('/api/')) return reply.sendFile('index.html');
    return reply.status(404).send({ error: 'not_found', message: 'Introuvable.' });
  });
}
