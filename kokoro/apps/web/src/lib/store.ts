import type {
  AbsenceView,
  ActionResult,
  AiStatusView,
  BubbleView,
  CharacterView,
  InventoryItemView,
  JournalEntryView,
  MessageView,
  NotificationView,
  RewardView,
  UserView,
  VisitView,
  WorldView,
} from '@kokoro/shared';
import { create } from 'zustand';
import { ApiError, api } from './api.ts';

export type Phase = 'loading' | 'auth' | 'adopt' | 'egg' | 'alive' | 'offline';
export type Panel = null | 'profile' | 'appearance' | 'journal' | 'gallery' | 'memories' | 'settings' | 'inventory' | 'shop' | 'notifications';

/** Bulle affichée au-dessus du personnage. `key` change à chaque nouvelle bulle (relance l'animation). */
export interface SpeechBubble extends BubbleView {
  key: number;
  /** Texte en cours d'arrivée (streaming) : la bulle ne doit pas encore disparaître. */
  streaming: boolean;
}

interface AppState {
  phase: Phase;
  user: UserView | null;
  character: CharacterView | null;
  world: WorldView | null;
  inventory: InventoryItemView[];
  stars: number;
  ai: AiStatusView | null;
  panel: Panel;
  bubble: SpeechBubble | null;
  /** Accueil après une absence (résumé et/ou récompense), affiché jusqu'à ce que l'utilisateur le ferme. */
  welcome: { absence: AbsenceView | null; reward: RewardView | null } | null;
  notifications: NotificationView[];
  unreadNotifications: number;
  /** Prises de parole spontanées reçues par le fil (la conversation s'y abonne). */
  incoming: MessageView[];
  /** Instant (horloge du serveur) à partir duquel demander les nouveautés. */
  feedCursor: string | null;
  /** Dernières lignes du journal de vie (narration discrète), de la plus récente à la plus ancienne. */
  journal: JournalEntryView[];
  loadJournal(): Promise<void>;
  /** Ligne de narration ponctuelle (action lancée pendant la conversation…), affichée par la bande de narration. */
  notice: { key: number; icon: string; text: string } | null;
  narrate(line: { icon: string; text: string }): void;
  boot(): Promise<void>;
  /** Ouverture ou retour sur l'application : rattrapage, accueil, récompense. */
  visit(): Promise<void>;
  /** Nouveautés : prises de parole spontanées et notifications. */
  pollFeed(): Promise<void>;
  dismissWelcome(): void;
  markNotificationsRead(): Promise<void>;
  setUser(user: UserView | null): void;
  setCharacter(character: CharacterView | null): void;
  refreshCharacter(): Promise<void>;
  loadWorld(): Promise<void>;
  loadInventory(): Promise<void>;
  /** Remplace l'état local par l'état complet renvoyé par le serveur après une action. */
  applyAction(result: ActionResult): void;
  setInventory(inventory: InventoryItemView[], stars: number): void;
  say(bubble: BubbleView | null, streaming?: boolean): void;
  openPanel(panel: Panel): void;
  logout(): Promise<void>;
}

const phaseFor = (character: CharacterView | null): Phase => (!character ? 'adopt' : character.status === 'egg' ? 'egg' : 'alive');

let bubbleKey = 0;

export const useApp = create<AppState>((set, get) => ({
  phase: 'loading',
  user: null,
  character: null,
  world: null,
  inventory: [],
  stars: 0,
  ai: null,
  panel: null,
  bubble: null,
  welcome: null,
  notifications: [],
  unreadNotifications: 0,
  incoming: [],
  feedCursor: null,
  journal: [],
  notice: null,

  narrate(line) {
    set({ notice: { ...line, key: ++bubbleKey } });
  },

  async loadJournal() {
    const { entries } = await api.journal();
    set({ journal: entries });
  },

  async boot() {
    try {
      const [{ user }, ai] = await Promise.all([api.me(), api.aiStatus()]);
      set({ user, ai, stars: user.stars });
      applyVisit(await api.visit());
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) {
        set({ phase: 'auth', user: null, character: null, ai: await api.aiStatus().catch(() => null) });
        return;
      }
      set({ phase: 'offline' });
    }
  },

  setUser(user) {
    set(user ? { user, stars: user.stars } : { user });
  },

  setCharacter(character) {
    set({ character, phase: get().user ? phaseFor(character) : 'auth' });
  },

  async refreshCharacter() {
    const { character } = await api.character();
    set({ character, phase: phaseFor(character) });
  },

  async loadWorld() {
    const { world } = await api.world();
    set({ world });
  },

  async loadInventory() {
    const { inventory, stars } = await api.inventory();
    set({ inventory, stars });
  },

  applyAction(result) {
    // La réaction est déjà affichée : le fil ne doit pas la redonner.
    set({
      character: result.character,
      world: result.world,
      inventory: result.inventory,
      stars: result.stars,
      feedCursor: latest(get().feedCursor, result.character.serverTime),
    });
    if (result.bubble) get().say(result.bubble);
  },

  setInventory(inventory, stars) {
    set({ inventory, stars });
  },

  async visit() {
    applyVisit(await api.visit());
  },

  async pollFeed() {
    const after = get().feedCursor ?? get().character?.serverTime;
    const feed = await api.feed(after ?? undefined);
    const last = feed.messages.at(-1);
    set({ notifications: feed.notifications, unreadNotifications: feed.unreadNotifications });
    if (!last) return;
    set({ feedCursor: last.createdAt, incoming: feed.messages });
    get().say({
      text: last.content,
      expression: last.expression ?? 'neutral',
      reaction: null,
      source: last.source === 'ai' ? 'ai' : 'script',
      artwork: last.artwork,
    });
  },

  dismissWelcome() {
    set({ welcome: null });
  },

  async markNotificationsRead() {
    if (get().unreadNotifications === 0) return;
    await api.readNotifications();
    // La liste affichée garde la mise en avant des nouveautés jusqu'au prochain rafraîchissement.
    set({ unreadNotifications: 0 });
  },

  say(bubble, streaming = false) {
    if (!bubble) {
      set({ bubble: null });
      return;
    }
    const current = get().bubble;
    // Une bulle en cours de streaming grandit puis se termine : même clé, pour ne pas relancer l'animation d'apparition.
    const key = current?.streaming ? current.key : ++bubbleKey;
    set({ bubble: { ...bubble, key, streaming } });
  },

  openPanel(panel) {
    set({ panel });
  },

  async logout() {
    await api.logout().catch(() => undefined);
    set({
      user: null,
      character: null,
      world: null,
      inventory: [],
      stars: 0,
      panel: null,
      bubble: null,
      welcome: null,
      notifications: [],
      unreadNotifications: 0,
      incoming: [],
      feedCursor: null,
      journal: [],
      notice: null,
      phase: 'auth',
    });
  },
}));

const latest = (a: string | null, b: string): string => (a && a > b ? a : b);

function applyVisit(visit: VisitView): void {
  const { user, stars, welcome, feedCursor } = useApp.getState();
  useApp.setState({
    character: visit.character,
    phase: user ? phaseFor(visit.character) : 'auth',
    stars: visit.reward?.stars ?? stars,
    unreadNotifications: visit.unreadNotifications,
    // Une visite sans nouveauté (simple retour sur l'onglet) ne ferme pas une carte d'accueil encore affichée.
    welcome: visit.absence || visit.reward ? { absence: visit.absence, reward: visit.reward } : welcome,
    feedCursor: visit.character ? latest(feedCursor, visit.character.serverTime) : null,
  });
  if (visit.bubble) useApp.getState().say(visit.bubble);
}
