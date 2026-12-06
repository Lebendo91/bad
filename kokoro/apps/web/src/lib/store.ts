import type { ActionResult, AiStatusView, BubbleView, CharacterView, InventoryItemView, UserView, WorldView } from '@kokoro/shared';
import { create } from 'zustand';
import { ApiError, api } from './api.ts';

export type Phase = 'loading' | 'auth' | 'adopt' | 'egg' | 'alive' | 'offline';
export type Panel = null | 'profile' | 'memories' | 'settings' | 'inventory' | 'shop' | 'decor';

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
  boot(): Promise<void>;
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

  async boot() {
    try {
      const [{ user }, ai] = await Promise.all([api.me(), api.aiStatus()]);
      const { character } = await api.character();
      set({ user, ai, character, stars: user.stars, phase: phaseFor(character) });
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
    set({ character: result.character, world: result.world, inventory: result.inventory, stars: result.stars });
    if (result.bubble) get().say(result.bubble);
  },

  setInventory(inventory, stars) {
    set({ inventory, stars });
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
    set({ user: null, character: null, world: null, inventory: [], stars: 0, panel: null, bubble: null, phase: 'auth' });
  },
}));
