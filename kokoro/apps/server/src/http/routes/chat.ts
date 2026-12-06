import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { AiUnavailableError } from '../../AI/GroqProvider.ts';
import { MAX_USER_MESSAGE } from '../../AI/ConversationEngine.ts';
import type { AppContext } from '../../context.ts';
import { HttpError, parse } from '../errors.ts';
import { requireUser } from '../session.ts';

const ChatBody = z.object({ text: z.string().trim().min(1, 'message vide').max(MAX_USER_MESSAGE) }).strict();
const HistoryQuery = z.object({ before: z.iso.datetime().optional(), limit: z.coerce.number().int().min(1).max(100).optional() });

export async function chatRoutes(app: FastifyInstance, ctx: AppContext): Promise<void> {
  app.get('/api/chat/history', async (request) => {
    const user = requireUser(request);
    const query = parse(HistoryQuery, request.query);
    const id = await ctx.characters.requireIdForUser(user.id);
    return { messages: await ctx.conversation.history(id, { before: query.before ? new Date(query.before) : undefined, limit: query.limit }) };
  });

  /**
   * Conversation en streaming (Server-Sent Events) :
   * `delta` pour chaque morceau de texte, puis `done` (échange complet) ou `error`.
   */
  app.post('/api/chat', { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } }, async (request, reply) => {
    const user = requireUser(request);
    const body = parse(ChatBody, request.body);
    const id = await ctx.characters.requireIdForUser(user.id);
    const character = await ctx.db.character.findUniqueOrThrow({ where: { id }, select: { status: true } });
    if (character.status !== 'alive') throw new HttpError(409, 'not_hatched', "Ton compagnon n'est pas encore né.");

    reply.hijack();
    const res = reply.raw;
    res.writeHead(200, {
      'content-type': 'text/event-stream; charset=utf-8',
      'cache-control': 'no-cache, no-transform',
      connection: 'keep-alive',
      'x-accel-buffering': 'no',
      'x-content-type-options': 'nosniff',
    });
    const controller = new AbortController();
    res.on('close', () => {
      if (!res.writableEnded) controller.abort();
    });
    const send = (event: string, data: unknown) => {
      if (!res.writableEnded) res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
    };
    try {
      const turn = await ctx.conversation.send(user, id, body.text, (text) => send('delta', { text }), controller.signal);
      send('done', turn);
    } catch (error) {
      const code = error instanceof AiUnavailableError ? `ai_${error.reason}` : 'internal';
      if (!(error instanceof AiUnavailableError)) request.log.error({ err: error }, 'Erreur de conversation');
      send('error', { code, message: error instanceof AiUnavailableError ? error.message : 'Une erreur est survenue.' });
    } finally {
      res.end();
    }
  });
}
