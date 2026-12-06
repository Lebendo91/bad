import type {
  ActionResult,
  ActivityKind,
  AiStatusView,
  Appearance,
  ArtworkView,
  CharacterView,
  FeedView,
  InventoryItemView,
  JournalEntryView,
  MemoryType,
  MemoryView,
  MessageView,
  ProfileView,
  RoomId,
  ShopItemView,
  UserSettings,
  UserView,
  VisitView,
  WorldView,
} from '@kokoro/shared';

/** Erreur renvoyée par l'API : `message` est rédigé pour être affiché tel quel. */
export class ApiError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
    options?: ErrorOptions,
  ) {
    super(message, options);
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
  } catch (error) {
    throw new ApiError(0, 'network', 'Impossible de joindre le serveur. Vérifie ta connexion.', { cause: error });
  }
  const data = (await res.json().catch(() => ({}))) as { error?: string; message?: string };
  if (!res.ok) throw new ApiError(res.status, data.error ?? 'unknown', data.message ?? 'Une erreur est survenue.');
  return data as T;
}

export const api = {
  me: () => request<{ user: UserView }>('GET', '/api/me'),
  register: (input: { email: string; password: string; displayName: string; timezone: string }) =>
    request<{ user: UserView }>('POST', '/api/auth/register', input),
  login: (input: { email: string; password: string }) => request<{ user: UserView }>('POST', '/api/auth/login', input),
  logout: () => request<{ ok: true }>('POST', '/api/auth/logout', {}),
  updateSettings: (patch: Partial<UserSettings>) => request<{ user: UserView }>('PATCH', '/api/me/settings', patch),
  aiStatus: () => request<AiStatusView>('GET', '/api/ai/status'),

  character: () => request<{ character: CharacterView | null }>('GET', '/api/character'),
  adopt: () => request<{ character: CharacterView }>('POST', '/api/character/adopt', {}),
  hatch: (input: { name: string; pronoun: 'il' | 'elle' | 'iel' }) => request<{ character: CharacterView }>('POST', '/api/character/hatch', input),
  profile: () => request<{ profile: ProfileView }>('GET', '/api/character/profile'),
  updateAppearance: (patch: Partial<Appearance>) => request<{ character: CharacterView }>('PATCH', '/api/character/appearance', patch),
  journal: (before?: string) => request<{ entries: JournalEntryView[] }>('GET', `/api/journal${before ? `?before=${encodeURIComponent(before)}` : ''}`),
  artworks: (before?: string) => request<{ artworks: ArtworkView[] }>('GET', `/api/artworks${before ? `?before=${encodeURIComponent(before)}` : ''}`),
  memories: (type?: MemoryType) => request<{ memories: MemoryView[] }>('GET', `/api/character/memories${type ? `?type=${type}` : ''}`),
  pinMemory: (id: string, pinned: boolean) => request<{ ok: true }>('PATCH', `/api/character/memories/${encodeURIComponent(id)}`, { pinned }),
  forgetMemory: (id: string) => request<{ ok: true }>('DELETE', `/api/character/memories/${encodeURIComponent(id)}`),

  visit: () => request<VisitView>('POST', '/api/visit', {}),
  feed: (after?: string) => request<FeedView>('GET', `/api/feed${after ? `?after=${encodeURIComponent(after)}` : ''}`),
  readNotifications: () => request<{ updated: number }>('POST', '/api/notifications/read', {}),

  chatHistory: () => request<{ messages: MessageView[] }>('GET', '/api/chat/history'),
  gift: (itemId: string) => request<ActionResult>('POST', '/api/character/gift', { itemId }),
  pat: () => request<ActionResult>('POST', '/api/character/interact', { kind: 'pat' }),
  suggest: (activity: ActivityKind, objectId?: string) => request<ActionResult>('POST', '/api/character/interact', { kind: 'suggest', activity, objectId }),

  world: () => request<{ world: WorldView }>('GET', '/api/world'),
  inventory: () => request<{ inventory: InventoryItemView[]; stars: number }>('GET', '/api/inventory'),
  shop: () => request<{ items: ShopItemView[] }>('GET', '/api/shop'),
  buy: (itemId: string, quantity = 1) => request<{ stars: number; inventory: InventoryItemView[] }>('POST', '/api/shop/buy', { itemId, quantity }),
  place: (itemId: string, roomId: RoomId, slotId: string | null) => request<ActionResult>('POST', '/api/world/place', { itemId, roomId, slotId }),
  move: (objectId: string, roomId: RoomId, slotId: string | null) => request<ActionResult>('POST', '/api/world/move', { objectId, roomId, slotId }),
  pickUp: (objectId: string) => request<ActionResult>('POST', '/api/world/pickup', { objectId }),
  decorate: (roomId: RoomId, patch: { wallpaper?: string; floor?: string }) =>
    request<ActionResult>('PATCH', `/api/world/rooms/${encodeURIComponent(roomId)}`, patch),
};
