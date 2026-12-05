import type { AiStatusView, CharacterView, UserView } from '@kokoro/shared';
import { create } from 'zustand';
import { api, ApiError } from './api.ts';

export type Phase = 'loading' | 'auth' | 'adopt' | 'egg' | 'alive' | 'offline';
export type Panel = null | 'profile' | 'memories' | 'settings' | 'inventory' | 'shop' | 'decor';

interface AppState {
  phase: Phase;
  user: UserView | null;
  character: CharacterView | null;
  ai: AiStatusView | null;
  panel: Panel;
  boot(): Promise<void>;
  setUser(user: UserView | null): void;
  setCharacter(character: CharacterView | null): void;
  refreshCharacter(): Promise<void>;
  openPanel(panel: Panel): void;
  logout(): Promise<void>;
}

const phaseFor = (character: CharacterView | null): Phase => (!character ? 'adopt' : character.status === 'egg' ? 'egg' : 'alive');

export const useApp = create<AppState>((set, get) => ({
  phase: 'loading',
  user: null,
  character: null,
  ai: null,
  panel: null,

  async boot() {
    try {
      const [{ user }, ai] = await Promise.all([api.me(), api.aiStatus()]);
      const { character } = await api.character();
      set({ user, ai, character, phase: phaseFor(character) });
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) {
        set({ phase: 'auth', user: null, character: null, ai: await api.aiStatus().catch(() => null) });
        return;
      }
      set({ phase: 'offline' });
    }
  },

  setUser(user) {
    set({ user });
  },

  setCharacter(character) {
    set({ character, phase: get().user ? phaseFor(character) : 'auth' });
  },

  async refreshCharacter() {
    const { character } = await api.character();
    set({ character, phase: phaseFor(character) });
  },

  openPanel(panel) {
    set({ panel });
  },

  async logout() {
    await api.logout().catch(() => undefined);
    set({ user: null, character: null, panel: null, phase: 'auth' });
  },
}));
