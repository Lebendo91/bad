import { createHash, randomBytes } from 'node:crypto';
import { hash, verify } from '@node-rs/argon2';
import type { UserSettings, UserView } from '@kokoro/shared';
import type { Db } from '../db.ts';
import type { User } from '../generated/prisma/client.ts';
import { isValidTimeZone } from '../lib/clock.ts';

export const SESSION_TTL_MS = 30 * 24 * 3_600_000;

/** Paramètres Argon2id (recommandations OWASP : m=19 Mio, t=2, p=1). */
const ARGON2_OPTIONS = { memoryCost: 19_456, timeCost: 2, parallelism: 1 } as const;

export class AuthError extends Error {
  constructor(
    readonly code: 'email_taken' | 'invalid_credentials',
    message: string,
  ) {
    super(message);
    this.name = 'AuthError';
  }
}

export const DEFAULT_SETTINGS: UserSettings = {
  timezone: 'Europe/Paris',
  notificationFrequency: 'normal',
  reducedMotion: false,
  sound: true,
};

export function hashToken(token: string): string {
  return createHash('sha256').update(token).digest('hex');
}

export function toUserView(user: User): UserView {
  return { id: user.id, email: user.email, displayName: user.displayName, stars: user.stars, settings: readSettings(user.settings) };
}

/** Les réglages sont stockés en JSON : on les relit défensivement. */
export function readSettings(raw: unknown): UserSettings {
  const s = (raw && typeof raw === 'object' ? raw : {}) as Partial<UserSettings>;
  return {
    timezone: typeof s.timezone === 'string' && isValidTimeZone(s.timezone) ? s.timezone : DEFAULT_SETTINGS.timezone,
    notificationFrequency: s.notificationFrequency === 'off' || s.notificationFrequency === 'rare' ? s.notificationFrequency : 'normal',
    reducedMotion: s.reducedMotion === true,
    sound: s.sound !== false,
  };
}

export class AuthService {
  /** Empreinte factice : égalise le temps de réponse quand l'e-mail n'existe pas. */
  private dummyHash: Promise<string> | null = null;

  constructor(private readonly db: Db) {}

  async register(input: { email: string; password: string; displayName: string; timezone?: string }): Promise<{ user: User; token: string }> {
    const email = input.email.trim().toLowerCase();
    const existing = await this.db.user.findUnique({ where: { email }, select: { id: true } });
    if (existing) throw new AuthError('email_taken', 'Un compte existe déjà avec cet e-mail.');
    const settings: UserSettings = {
      ...DEFAULT_SETTINGS,
      timezone: input.timezone && isValidTimeZone(input.timezone) ? input.timezone : DEFAULT_SETTINGS.timezone,
    };
    const passwordHash = await hash(input.password, ARGON2_OPTIONS);
    try {
      const user = await this.db.user.create({ data: { email, passwordHash, displayName: input.displayName.trim(), settings: { ...settings } } });
      return { user, token: await this.createSession(user.id) };
    } catch (error) {
      // Course entre deux inscriptions simultanées : la contrainte d'unicité tranche.
      if ((error as { code?: string }).code === 'P2002') throw new AuthError('email_taken', 'Un compte existe déjà avec cet e-mail.');
      throw error;
    }
  }

  async login(emailInput: string, password: string): Promise<{ user: User; token: string }> {
    const email = emailInput.trim().toLowerCase();
    const user = await this.db.user.findUnique({ where: { email } });
    if (!user) {
      await verify(await this.getDummyHash(), password).catch(() => false);
      throw new AuthError('invalid_credentials', 'E-mail ou mot de passe incorrect.');
    }
    const ok = await verify(user.passwordHash, password).catch(() => false);
    if (!ok) throw new AuthError('invalid_credentials', 'E-mail ou mot de passe incorrect.');
    return { user, token: await this.createSession(user.id) };
  }

  async logout(token: string): Promise<void> {
    await this.db.session.deleteMany({ where: { id: hashToken(token) } });
  }

  /** Retrouve l'utilisateur d'un jeton valide ; prolonge la session à mi-vie. */
  async authenticate(token: string): Promise<User | null> {
    const session = await this.db.session.findUnique({ where: { id: hashToken(token) }, include: { user: true } });
    if (!session) return null;
    const now = Date.now();
    if (session.expiresAt.getTime() <= now) {
      await this.db.session.deleteMany({ where: { id: session.id } });
      return null;
    }
    if (session.expiresAt.getTime() - now < SESSION_TTL_MS / 2) {
      await this.db.session.update({ where: { id: session.id }, data: { expiresAt: new Date(now + SESSION_TTL_MS) } });
    }
    return session.user;
  }

  async purgeExpiredSessions(): Promise<number> {
    const { count } = await this.db.session.deleteMany({ where: { expiresAt: { lt: new Date() } } });
    return count;
  }

  private async createSession(userId: string): Promise<string> {
    const token = randomBytes(32).toString('base64url');
    await this.db.session.create({ data: { id: hashToken(token), userId, expiresAt: new Date(Date.now() + SESSION_TTL_MS) } });
    return token;
  }

  private getDummyHash(): Promise<string> {
    this.dummyHash ??= hash(randomBytes(16).toString('hex'), ARGON2_OPTIONS);
    return this.dummyHash;
  }
}
