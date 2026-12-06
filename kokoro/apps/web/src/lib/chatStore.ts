import type { ChatActionView, MessageView } from '@kokoro/shared';
import { create } from 'zustand';
import { actionNarration } from '../ui/items.ts';
import { ApiError, api } from './api.ts';
import { streamChat } from './chat.ts';
import { useApp } from './store.ts';

interface ChatState {
  open: boolean;
  messages: MessageView[];
  /** Raison de l'absence de l'IA, par identifiant de réponse écrite (connue pour les échanges de cette session). */
  failures: Record<string, string>;
  /** Intention exprimée par une réplique, et si elle a réellement été lancée (échanges de cette session). */
  actions: Record<string, ChatActionView>;
  sending: boolean;
  /** Message de l'utilisateur affiché tout de suite, en attendant la confirmation du serveur. */
  pendingUser: string | null;
  /** Réponse en cours d'arrivée (null hors streaming). */
  draft: string | null;
  error: string | null;
  setOpen(open: boolean): void;
  load(): Promise<void>;
  send(text: string): Promise<void>;
  cancel(): void;
  reset(): void;
}

let controller: AbortController | null = null;

const INITIAL = { open: false, messages: [], failures: {}, actions: {}, sending: false, pendingUser: null, draft: null, error: null };

export const useChat = create<ChatState>((set, get) => ({
  ...INITIAL,

  setOpen(open) {
    set({ open });
    // L'historique est relu à chaque ouverture : les réactions aux cadeaux s'y ajoutent aussi.
    if (open && !get().sending) void get().load();
  },

  async load() {
    try {
      const { messages } = await api.chatHistory();
      if (!get().sending) set({ messages, error: null });
    } catch (error) {
      set({ error: error instanceof ApiError ? error.message : 'Impossible de charger la conversation.' });
    }
  },

  async send(text) {
    const trimmed = text.trim();
    if (!trimmed || get().sending) return;
    controller = new AbortController();
    set({ sending: true, pendingUser: trimmed, draft: '', error: null });
    const app = useApp.getState();
    const expression = app.character?.mood.expression ?? 'neutral';
    let draft = '';
    try {
      const turn = await streamChat(
        trimmed,
        (delta) => {
          draft += delta;
          set({ draft });
          useApp.getState().say({ text: draft.trim(), expression, reaction: null, source: 'ai' }, true);
        },
        controller.signal,
      );
      set((s) => ({
        messages: [...s.messages, turn.userMessage, turn.reply],
        failures: turn.aiFailure ? { ...s.failures, [turn.reply.id]: turn.aiFailure } : s.failures,
        actions: turn.action ? { ...s.actions, [turn.reply.id]: turn.action } : s.actions,
      }));
      const current = useApp.getState();
      current.setCharacter(turn.character);
      if (turn.action) current.narrate(actionNarration(turn.action, turn.character.name ?? ''));
      current.say({
        text: turn.reply.content,
        expression: turn.reply.expression ?? 'neutral',
        reaction: null,
        source: turn.reply.source === 'ai' ? 'ai' : 'script',
      });
    } catch (error) {
      useApp.getState().say(null);
      set({ error: error instanceof ApiError ? error.message : 'Une erreur est survenue.' });
      // Le serveur a pu enregistrer le message malgré l'erreur : on se recale sur son historique.
      set({ sending: false, pendingUser: null, draft: null });
      await get().load();
    } finally {
      controller = null;
      set({ sending: false, pendingUser: null, draft: null });
    }
  },

  cancel() {
    controller?.abort();
  },

  reset() {
    controller?.abort();
    set(INITIAL);
  },
}));

useApp.subscribe((state, previous) => {
  // À la déconnexion, la conversation de l'ancien compte ne doit pas rester en mémoire.
  if (previous.user && !state.user) useChat.getState().reset();
  // Les prises de parole spontanées rejoignent le fil de la conversation.
  if (state.incoming !== previous.incoming && state.incoming.length > 0) {
    useChat.setState((chat) => {
      const known = new Set(chat.messages.map((m) => m.id));
      const fresh = state.incoming.filter((m) => !known.has(m.id));
      return fresh.length > 0 ? { messages: [...chat.messages, ...fresh] } : {};
    });
  }
});
