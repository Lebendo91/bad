import type { AiStatusView, CharacterView, MemoryType, MemoryView, ProfileView, UserSettings, UserView } from '@kokoro/shared';

/** Erreur renvoyée par l'API : `message` est rédigé pour être affiché tel quel. */
export class ApiError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
    this.name = 'ApiError';
  }
}

async function request<T>(method: string, path: string, body?: unknown): Promise<T> {
  let res: Response;
  try {
    res = await fetch(path, {
      method,
      credentials: 'same-origin',
      headers: body === undefined ? {} : { 'content-type': 'application/json' },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
  } catch {
    throw new ApiError(0, 'network', 'Impossible de joindre le serveur. Vérifie ta connexion.');
  }
  const data = (await res.json().catch(() => ({}))) as { error?: string; message?: string };
  if (!res.ok) throw new ApiError(res.status, data.error ?? 'unknown', data.message ?? 'Une erreur est survenue.');
  return data as T;
}

export const api = {
  me: () => request<{ user: UserView }>('GET', '/api/me'),
  register: (input: { email: string; password: string; displayName: string; timezone: string }) => request<{ user: UserView }>('POST', '/api/auth/register', input),
  login: (input: { email: string; password: string }) => request<{ user: UserView }>('POST', '/api/auth/login', input),
  logout: () => request<{ ok: true }>('POST', '/api/auth/logout', {}),
  updateSettings: (patch: Partial<UserSettings>) => request<{ user: UserView }>('PATCH', '/api/me/settings', patch),
  aiStatus: () => request<AiStatusView>('GET', '/api/ai/status'),

  character: () => request<{ character: CharacterView | null }>('GET', '/api/character'),
  adopt: () => request<{ character: CharacterView }>('POST', '/api/character/adopt', {}),
  hatch: (input: { name: string; pronoun: 'il' | 'elle' | 'iel' }) => request<{ character: CharacterView }>('POST', '/api/character/hatch', input),
  profile: () => request<{ profile: ProfileView }>('GET', '/api/character/profile'),
  memories: (type?: MemoryType) => request<{ memories: MemoryView[] }>('GET', `/api/character/memories${type ? `?type=${type}` : ''}`),
  pinMemory: (id: string, pinned: boolean) => request<{ ok: true }>('PATCH', `/api/character/memories/${encodeURIComponent(id)}`, { pinned }),
  forgetMemory: (id: string) => request<{ ok: true }>('DELETE', `/api/character/memories/${encodeURIComponent(id)}`),
};
