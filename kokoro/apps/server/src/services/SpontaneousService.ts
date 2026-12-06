import { appendCharacterMessage } from '../AI/ConversationEngine.ts';
import type { Tx } from '../AI/MemoryEngine.ts';
import type { Db } from '../db.ts';
import { localDay } from '../lib/clock.ts';
import { pickSpontaneous } from '../simulation/spontaneous.ts';
import type { SimEvent, SimState } from '../simulation/types.ts';
import { readSettings } from './AuthService.ts';
import type { LoadedCharacter } from './CharacterStore.ts';
import { toArtworkView } from './views.ts';

const eventAt = (e: SimEvent): number => (e.type === 'shareable' ? e.shareable.at : e.at);

/**
 * Applique la sélection des moments spontanés à un lot d'événements simulés : notifications dans
 * l'application (utilisateur absent) ou prise de parole (utilisateur présent). Les écritures sont
 * renvoyées pour être faites dans la même transaction que la sauvegarde de l'état.
 */
export class SpontaneousService {
  constructor(private readonly db: Db) {}

  async consider(
    loaded: LoadedCharacter,
    state: SimState,
    events: SimEvent[],
    now: number,
    present: boolean,
  ): Promise<((tx: Tx) => Promise<void>) | undefined> {
    if (events.length === 0 || loaded.character.status !== 'alive') return undefined;
    const characterId = loaded.character.id;
    const settings = readSettings(loaded.user.settings);

    const notificationsByDay: Record<string, number> = {};
    const recentBodies = new Set<string>();
    if (!present) {
      const from = Math.min(...events.map(eventAt)) - 3 * 86_400_000;
      const existing = await this.db.notification.findMany({
        where: { characterId, createdAt: { gte: new Date(from) } },
        select: { createdAt: true, body: true },
      });
      for (const n of existing) {
        const day = localDay(n.createdAt.getTime(), state.timezone);
        notificationsByDay[day] = (notificationsByDay[day] ?? 0) + 1;
        recentBodies.add(n.body);
      }
    }

    const outcome = pickSpontaneous(state, events, {
      name: loaded.character.name ?? 'Ton compagnon',
      present,
      frequency: settings.notificationFrequency,
      timezone: state.timezone,
      notificationsByDay,
      recentBodies,
      now,
    });
    if (!outcome.bubble && outcome.notifications.length === 0) return undefined;

    return async (tx) => {
      if (outcome.notifications.length > 0) {
        await tx.notification.createMany({
          data: outcome.notifications.map((n) => ({
            userId: loaded.user.id,
            characterId,
            kind: n.kind,
            title: n.title,
            body: n.body,
            priority: n.priority,
            createdAt: new Date(n.at),
          })),
        });
      }
      if (outcome.bubble) {
        let { bubble } = outcome.bubble;
        const { artworkStartedAt } = outcome.bubble;
        // L'œuvre vient d'être écrite dans cette même transaction : la bulle la montre.
        if (artworkStartedAt !== null) {
          const artwork = await tx.artwork.findUnique({ where: { characterId_startedAt: { characterId, startedAt: new Date(artworkStartedAt) } } });
          if (artwork) bubble = { ...bubble, artwork: toArtworkView(artwork) };
        }
        await appendCharacterMessage(tx, characterId, bubble, now);
      }
    };
  }
}
