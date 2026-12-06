import type { ChatTurnView } from '@kokoro/shared';
import { ApiError } from './api.ts';
import { SseParser } from './sse.ts';

/** Pourquoi l'IA n'a pas répondu, en mots simples (affiché sous une réaction écrite). */
export const AI_FAILURE_TEXT: Record<string, string> = {
  not_configured: "L'IA n'est pas configurée sur ce serveur.",
  rate_limited: 'Trop de messages à la fois : réessaie dans un petit moment.',
  budget_exceeded: "Le quota d'IA du jour est atteint.",
  circuit_open: "L'IA est momentanément indisponible.",
  timeout: "L'IA a mis trop de temps à répondre.",
  upstream: "L'IA est momentanément indisponible.",
  auth: "La clé d'IA du serveur est refusée.",
  aborted: 'Réponse interrompue.',
};

export const aiFailureText = (reason: string | null): string | null => (reason ? (AI_FAILURE_TEXT[reason] ?? "L'IA est momentanément indisponible.") : null);

/**
 * Envoie un message et lit la réponse en streaming : `onDelta` reçoit chaque morceau de texte,
 * la promesse se résout avec l'échange complet (déjà enregistré côté serveur).
 */
export async function streamChat(text: string, onDelta: (text: string) => void, signal?: AbortSignal): Promise<ChatTurnView> {
  let res: Response;
  try {
    res = await fetch('/api/chat', {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'content-type': 'application/json', accept: 'text/event-stream' },
      body: JSON.stringify({ text }),
      signal,
    });
  } catch (error) {
    if (signal?.aborted) throw new ApiError(0, 'aborted', 'Message annulé.');
    throw new ApiError(0, 'network', 'Impossible de joindre le serveur. Vérifie ta connexion.', { cause: error });
  }
  if (!res.ok || !res.body) {
    const data = (await res.json().catch(() => ({}))) as { error?: string; message?: string };
    throw new ApiError(res.status, data.error ?? 'unknown', data.message ?? 'Une erreur est survenue.');
  }

  const reader = res.body.getReader();
  const decoder = new TextDecoder();
  const parser = new SseParser();
  try {
    for (;;) {
      const { value, done } = await reader.read();
      const chunk = done ? decoder.decode() : decoder.decode(value, { stream: true });
      for (const message of parser.push(chunk)) {
        const data = JSON.parse(message.data) as Record<string, unknown>;
        if (message.event === 'delta' && typeof data.text === 'string') onDelta(data.text);
        else if (message.event === 'done') return data as unknown as ChatTurnView;
        else if (message.event === 'error') throw new ApiError(502, String(data.code ?? 'internal'), String(data.message ?? 'Une erreur est survenue.'));
      }
      if (done) break;
    }
  } catch (error) {
    if (error instanceof ApiError) throw error;
    if (signal?.aborted) throw new ApiError(0, 'aborted', 'Message annulé.');
    throw new ApiError(0, 'stream_interrupted', 'La conversation a été interrompue.', { cause: error });
  } finally {
    reader.releaseLock();
  }
  throw new ApiError(0, 'stream_interrupted', 'La conversation a été interrompue.');
}
