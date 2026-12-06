import type { NotificationView } from '@kokoro/shared';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import { toMessageView } from '../../AI/ConversationEngine.ts';
import type { AppContext } from '../../context.ts';
import type { Notification } from '../../generated/prisma/client.ts';
import { parse } from '../errors.ts';
import { requireUser } from '../session.ts';

const FeedQuery = z.object({ after: z.iso.datetime().optional() });
const PageQuery = z
  .object({
    before: z.iso.datetime().optional(),
    limit: z.coerce.number().int().min(1).max(100).optional(),
  })
  .strict();
const ReadBody = z.object({ ids: z.array(z.string().min(1).max(64)).max(100).optional() }).strict();

const toNotificationView = (n: Notification): NotificationView => ({
  id: n.id,
  kind: n.kind,
  title: n.title,
  body: n.body,
  createdAt: n.createdAt.toISOString(),
  readAt: n.readAt?.toISOString() ?? null,
});

/** Vie autonome : retour de l'utilisateur, prises de parole spontanées, notifications. */
export async function lifeRoutes(app: FastifyInstance, ctx: AppContext): Promise<void> {
  /** À appeler à l'ouverture de l'application et au retour sur l'onglet. */
  app.post('/api/visit', async (request) => {
    const user = requireUser(request);
    return ctx.visits.visit(user);
  });

  app.get('/api/feed', async (request) => {
    const user = requireUser(request);
    const { after } = parse(FeedQuery, request.query);
    const id = await ctx.characters.findIdForUser(user.id);
    const [messages, notifications, unreadNotifications] = await Promise.all([
      id && after
        ? ctx.db.message.findMany({
            where: { conversation: { characterId: id }, initiative: true, createdAt: { gt: new Date(after) } },
            orderBy: { createdAt: 'asc' },
            take: 20,
            include: { artwork: true },
          })
        : [],
      ctx.db.notification.findMany({ where: { userId: user.id }, orderBy: { createdAt: 'desc' }, take: 30 }),
      ctx.db.notification.count({ where: { userId: user.id, readAt: null } }),
    ]);
    return { messages: messages.map(toMessageView), notifications: notifications.map(toNotificationView), unreadNotifications };
  });

  /** Journal de vie : narration des événements notables, du plus récent au plus ancien. */
  app.get('/api/journal', async (request) => {
    const user = requireUser(request);
    const { before, limit } = parse(PageQuery, request.query);
    const id = await ctx.characters.findIdForUser(user.id);
    if (!id) return { entries: [] };
    return { entries: await ctx.journal.journal(id, { before: before ? new Date(before) : undefined, limit }) };
  });

  /** Galerie des créations du personnage. */
  app.get('/api/artworks', async (request) => {
    const user = requireUser(request);
    const { before, limit } = parse(PageQuery, request.query);
    const id = await ctx.characters.findIdForUser(user.id);
    if (!id) return { artworks: [] };
    return { artworks: await ctx.journal.artworks(id, { before: before ? new Date(before) : undefined, limit }) };
  });

  app.post('/api/notifications/read', async (request) => {
    const user = requireUser(request);
    const { ids } = parse(ReadBody, request.body ?? {});
    const { count } = await ctx.db.notification.updateMany({
      where: { userId: user.id, readAt: null, ...(ids ? { id: { in: ids } } : {}) },
      data: { readAt: new Date(ctx.clock.now()) },
    });
    return { updated: count };
  });
}
