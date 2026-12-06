import { useEffect } from 'react';
import { useApp } from './store.ts';

const MAX_INTERVAL_MS = 20_000;
const MIN_INTERVAL_MS = 1_500;

/**
 * Garde l'affichage synchronisé avec la vie du personnage : rafraîchissement à la fin de l'activité
 * en cours (au plus toutes les 20 s), nouveautés du fil, et visite au retour sur l'onglet. Rien n'est
 * demandé quand l'onglet est caché : le serveur considère alors l'utilisateur absent, et c'est lui
 * qui décide si le retour compte comme une nouvelle visite (accueil, résumé, récompense du jour).
 */
export function useLifeLoop(): void {
  const character = useApp((s) => s.character);
  const refresh = useApp((s) => s.refreshCharacter);
  const pollFeed = useApp((s) => s.pollFeed);
  const visit = useApp((s) => s.visit);

  const endsAt = character?.activity.endsAt;
  const serverTime = character?.serverTime;
  useEffect(() => {
    if (!endsAt || !serverTime) return;
    const untilEnd = Date.parse(endsAt) - Date.parse(serverTime) + 600;
    const delay = Math.min(MAX_INTERVAL_MS, Math.max(MIN_INTERVAL_MS, untilEnd));
    const id = window.setTimeout(() => {
      if (document.hidden) return;
      void refresh()
        .then(pollFeed)
        .catch(() => undefined);
    }, delay);
    return () => window.clearTimeout(id);
  }, [endsAt, serverTime, refresh, pollFeed]);

  useEffect(() => {
    const onVisibility = () => {
      if (document.hidden) return;
      void visit()
        .then(pollFeed)
        .catch(() => undefined);
    };
    document.addEventListener('visibilitychange', onVisibility);
    return () => document.removeEventListener('visibilitychange', onVisibility);
  }, [pollFeed, visit]);
}
