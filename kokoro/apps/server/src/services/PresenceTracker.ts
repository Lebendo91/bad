import type { Clock } from '../lib/clock.ts';

/** Délai sans signe de vie au-delà duquel l'utilisateur est considéré parti (l'interface sonde toutes les 20 s). */
export const PRESENCE_WINDOW_MS = 75_000;

/**
 * Présence de l'utilisateur auprès de son personnage, déduite de son activité récente.
 *
 * La présence influence la simulation (besoin de compagnie, envie de venir dire bonjour). La
 * simulation étant calculée à la demande, il faut savoir quelle présence s'appliquait pendant
 * l'intervalle rattrapé : on retient celle utilisée lors de la dernière simulation, et l'instant
 * où l'utilisateur est réputé parti. En mémoire du processus : après un redémarrage, tout le monde
 * est absent jusqu'au prochain signe de vie, ce qui est l'hypothèse prudente.
 */
export class PresenceTracker {
  private readonly lastSeen = new Map<string, number>();
  private readonly simulated = new Map<string, boolean>();

  constructor(
    private readonly clock: Clock,
    private readonly windowMs = PRESENCE_WINDOW_MS,
  ) {}

  touch(characterId: string): void {
    this.lastSeen.set(characterId, this.clock.now());
  }

  isPresent(characterId: string): boolean {
    const at = this.lastSeen.get(characterId);
    return at !== undefined && this.clock.now() - at <= this.windowMs;
  }

  /** Instant à partir duquel l'utilisateur est réputé parti (null s'il n'a jamais été vu). */
  leftAt(characterId: string): number | null {
    const at = this.lastSeen.get(characterId);
    return at === undefined ? null : at + this.windowMs;
  }

  /** Présence retenue lors de la dernière simulation de ce personnage. */
  simulatedPresence(characterId: string): boolean {
    return this.simulated.get(characterId) ?? false;
  }

  markSimulated(characterId: string, present: boolean): void {
    if (present) this.simulated.set(characterId, true);
    else this.simulated.delete(characterId);
    // Les personnages dont l'utilisateur est parti depuis longtemps n'ont plus besoin d'être suivis.
    if (!present && !this.isPresent(characterId)) this.lastSeen.delete(characterId);
  }
}
