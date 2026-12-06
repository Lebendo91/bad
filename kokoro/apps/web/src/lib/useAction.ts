import type { ActionResult } from '@kokoro/shared';
import { useCallback, useState } from 'react';
import { ApiError } from './api.ts';
import { useApp } from './store.ts';

/**
 * Exécute un geste (caresse, proposition, pose d'un objet…) et applique l'état complet renvoyé par
 * le serveur. Renvoie `true` si l'action a réussi ; le message d'erreur du serveur est conservé.
 */
export function useAction() {
  const applyAction = useApp((s) => s.applyAction);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const run = useCallback(
    async (action: () => Promise<ActionResult>): Promise<boolean> => {
      setBusy(true);
      setError(null);
      try {
        applyAction(await action());
        return true;
      } catch (e) {
        setError(e instanceof ApiError ? e.message : 'Une erreur est survenue.');
        return false;
      } finally {
        setBusy(false);
      }
    },
    [applyAction],
  );

  return { busy, error, setError, run };
}
