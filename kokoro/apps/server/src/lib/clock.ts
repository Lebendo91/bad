import type { DayPhase } from '@kokoro/shared';

/** Heure locale décimale (ex. 13.5 = 13h30) dans le fuseau donné. */
export function localHour(epochMs: number, timeZone: string): number {
  const parts = new Intl.DateTimeFormat('en-GB', { timeZone, hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).formatToParts(
    new Date(epochMs),
  );
  const hour = Number(parts.find((p) => p.type === 'hour')?.value ?? 0);
  const minute = Number(parts.find((p) => p.type === 'minute')?.value ?? 0);
  return hour + minute / 60;
}

/** Jour calendaire local au format YYYY-MM-DD. */
export function localDay(epochMs: number, timeZone: string): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(epochMs));
}

export function dayPhaseAt(hour: number): DayPhase {
  if (hour >= 6 && hour < 11) return 'morning';
  if (hour >= 11 && hour < 17.5) return 'afternoon';
  if (hour >= 17.5 && hour < 21.5) return 'evening';
  return 'night';
}

export function isValidTimeZone(timeZone: string): boolean {
  try {
    new Intl.DateTimeFormat('en-GB', { timeZone });
    return true;
  } catch {
    return false;
  }
}

/** Millisecondes jusqu'à la prochaine occurrence de l'heure locale `targetHour`. */
export function msUntilLocalHour(epochMs: number, timeZone: string, targetHour: number): number {
  const now = localHour(epochMs, timeZone);
  let delta = targetHour - now;
  if (delta <= 0) delta += 24;
  return Math.round(delta * 3_600_000);
}

/** Horloge injectable : le temps simulé peut être accéléré en développement. */
export interface Clock {
  now(): number;
}

export const systemClock: Clock = { now: () => Date.now() };

export function scaledClock(scale: number, origin = Date.now()): Clock {
  if (scale === 1) return systemClock;
  return { now: () => origin + (Date.now() - origin) * scale };
}
