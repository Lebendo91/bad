import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { hashToken } from '../src/services/AuthService.ts';
import { createTestApp, registerUser, sessionCookie, type TestApp, uniqueEmail, WEB_ORIGIN } from './support/testApp.ts';

let t: TestApp;
beforeAll(async () => {
  t = await createTestApp();
});
afterAll(async () => {
  await t.cleanup();
});

const post = (url: string, payload: object, cookies?: Record<string, string>) =>
  t.app.inject({ method: 'POST', url, payload, headers: { origin: WEB_ORIGIN }, ...(cookies ? { cookies } : {}) });

describe('Comptes et sessions', () => {
  it('inscrit, stocke un hachage Argon2id et ouvre une session HttpOnly', async () => {
    const email = uniqueEmail('inscription');
    const res = await post('/api/auth/register', { email, password: 'un-mot-de-passe', displayName: 'Aya' });
    expect(res.statusCode).toBe(201);
    expect(res.json().user).toMatchObject({ email, displayName: 'Aya', stars: 40 });
    expect(res.json().user).not.toHaveProperty('passwordHash');

    const cookie = res.cookies.find((c) => c.name === 'kokoro_session');
    expect(cookie).toMatchObject({ httpOnly: true, sameSite: 'Lax', path: '/' });

    const user = await t.ctx.db.user.findUniqueOrThrow({ where: { email } });
    expect(user.passwordHash.startsWith('$argon2id$')).toBe(true);
    // Le jeton brut n'est jamais stocké : seule son empreinte l'est.
    const sessions = await t.ctx.db.session.findMany({ where: { userId: user.id } });
    expect(sessions).toHaveLength(1);
    expect(sessions[0]?.id).toMatch(/^[0-9a-f]{64}$/);
  });

  it('refuse un e-mail déjà utilisé (insensible à la casse)', async () => {
    const email = uniqueEmail('doublon');
    await post('/api/auth/register', { email, password: 'un-mot-de-passe', displayName: 'A' });
    const res = await post('/api/auth/register', { email: email.toUpperCase(), password: 'autre-mot-de-passe', displayName: 'B' });
    expect(res.statusCode).toBe(409);
  });

  it('valide les entrées', async () => {
    expect((await post('/api/auth/register', { email: 'pas-un-email', password: 'un-mot-de-passe', displayName: 'A' })).statusCode).toBe(400);
    expect((await post('/api/auth/register', { email: uniqueEmail(), password: 'court', displayName: 'A' })).statusCode).toBe(400);
  });

  it('connecte, identifie puis déconnecte', async () => {
    const email = uniqueEmail('connexion');
    await post('/api/auth/register', { email, password: 'un-mot-de-passe', displayName: 'Ren' });

    const bad = await post('/api/auth/login', { email, password: 'mauvais-mot-de-passe' });
    expect(bad.statusCode).toBe(401);
    const unknown = await post('/api/auth/login', { email: uniqueEmail('inconnu'), password: 'un-mot-de-passe' });
    expect(unknown.statusCode).toBe(401);
    expect(unknown.json().message).toBe(bad.json().message);

    const ok = await post('/api/auth/login', { email, password: 'un-mot-de-passe' });
    expect(ok.statusCode).toBe(200);
    const cookies = sessionCookie(ok);

    const me = await t.app.inject({ method: 'GET', url: '/api/me', cookies });
    expect(me.json().user.displayName).toBe('Ren');

    await post('/api/auth/logout', {}, cookies);
    const after = await t.app.inject({ method: 'GET', url: '/api/me', cookies });
    expect(after.statusCode).toBe(401);
  });

  it('rejette un cookie falsifié et une session expirée', async () => {
    const { cookies, user } = await registerUser(t.app);
    const forged = await t.app.inject({ method: 'GET', url: '/api/me', cookies: { kokoro_session: 'faux-jeton.signature' } });
    expect(forged.statusCode).toBe(401);

    await t.ctx.db.session.updateMany({ where: { userId: user.id }, data: { expiresAt: new Date(Date.now() - 1000) } });
    const expired = await t.app.inject({ method: 'GET', url: '/api/me', cookies });
    expect(expired.statusCode).toBe(401);
  });

  it('refuse une requête modifiante venant d\'une autre origine', async () => {
    const res = await t.app.inject({
      method: 'POST',
      url: '/api/auth/login',
      headers: { origin: 'https://site-malveillant.example' },
      payload: { email: uniqueEmail(), password: 'x' },
    });
    expect(res.statusCode).toBe(403);
  });

  it('met à jour les réglages avec validation du fuseau horaire', async () => {
    const { cookies } = await registerUser(t.app);
    const patch = (payload: object) => t.app.inject({ method: 'PATCH', url: '/api/me/settings', headers: { origin: WEB_ORIGIN }, cookies, payload });
    expect((await patch({ timezone: 'Mars/Olympus' })).statusCode).toBe(400);
    const ok = await patch({ timezone: 'Asia/Tokyo', notificationFrequency: 'rare' });
    expect(ok.json().user.settings).toMatchObject({ timezone: 'Asia/Tokyo', notificationFrequency: 'rare', sound: true });
  });

  it('expose l\'état de santé sans détail sensible', async () => {
    const res = await t.app.inject({ method: 'GET', url: '/api/health' });
    expect(res.json()).toEqual({ ok: true, database: true, ai: { configured: false, degraded: false } });
    expect(res.headers['x-content-type-options']).toBe('nosniff');
  });

  it('hashToken est stable et ne révèle pas le jeton', () => {
    expect(hashToken('abc')).toBe(hashToken('abc'));
    expect(hashToken('abc')).not.toContain('abc');
  });
});
