import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { AppContext } from '../../context.ts';
import { isValidTimeZone } from '../../lib/clock.ts';
import { readSettings, toUserView } from '../../services/AuthService.ts';
import { parse } from '../errors.ts';
import { clearSessionCookie, requireUser, setSessionCookie } from '../session.ts';

const Email = z.string().trim().toLowerCase().email('adresse e-mail invalide').max(254);
const Password = z.string().min(8, 'au moins 8 caractères').max(200);

const RegisterBody = z.object({
  email: Email,
  password: Password,
  displayName: z.string().trim().min(1, 'obligatoire').max(40),
  timezone: z.string().max(64).optional(),
});

const LoginBody = z.object({ email: Email, password: z.string().min(1).max(200) });

const SettingsBody = z
  .object({
    timezone: z.string().max(64).refine(isValidTimeZone, 'fuseau horaire inconnu'),
    notificationFrequency: z.enum(['off', 'rare', 'normal']),
    reducedMotion: z.boolean(),
    sound: z.boolean(),
  })
  .partial()
  .strict();

const ProfileBody = z.object({ displayName: z.string().trim().min(1).max(40) }).strict();

export async function authRoutes(app: FastifyInstance, ctx: AppContext): Promise<void> {
  const secure = ctx.config.env === 'production';
  const authLimit = { rateLimit: { max: ctx.limits.authPerMinute, timeWindow: '1 minute' } };

  app.post('/api/auth/register', { config: authLimit }, async (request, reply) => {
    const body = parse(RegisterBody, request.body);
    const { user, token } = await ctx.auth.register(body);
    setSessionCookie(reply, token, secure);
    return reply.status(201).send({ user: toUserView(user) });
  });

  app.post('/api/auth/login', { config: authLimit }, async (request, reply) => {
    const body = parse(LoginBody, request.body);
    const { user, token } = await ctx.auth.login(body.email, body.password);
    setSessionCookie(reply, token, secure);
    return { user: toUserView(user) };
  });

  app.post('/api/auth/logout', async (request, reply) => {
    if (request.sessionToken) await ctx.auth.logout(request.sessionToken);
    clearSessionCookie(reply, secure);
    return { ok: true };
  });

  app.get('/api/me', async (request) => ({ user: toUserView(requireUser(request)) }));

  app.patch('/api/me/settings', async (request) => {
    const user = requireUser(request);
    const patch = parse(SettingsBody, request.body);
    const settings = { ...readSettings(user.settings), ...patch };
    const updated = await ctx.db.user.update({ where: { id: user.id }, data: { settings: { ...settings } } });
    return { user: toUserView(updated) };
  });

  app.patch('/api/me', async (request) => {
    const user = requireUser(request);
    const body = parse(ProfileBody, request.body);
    const updated = await ctx.db.user.update({ where: { id: user.id }, data: { displayName: body.displayName } });
    return { user: toUserView(updated) };
  });
}
