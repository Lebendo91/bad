import { describe, expect, it } from 'vitest';
import { planTravel, positionAt, travelDistance } from './motion.ts';

describe('trajets dans la maison', () => {
  it('mesure une distance simple dans la même pièce', () => {
    expect(travelDistance('living', 0.2, 'living', 0.7)).toBeCloseTo(0.5);
  });

  it('traverse les pièces intermédiaires', () => {
    // chambre (0) → cuisine (2) : sortie droite, salon entier, entrée gauche
    const d = travelDistance('bedroom', 0.5, 'kitchen', 0.5);
    expect(d).toBeCloseTo(0.54 + 1.08 + 0.54);
  });

  it('court plus vite qu\'il ne marche', () => {
    const walk = planTravel('bedroom', 0.2, 'garden', 0.5, 'walk');
    const run = planTravel('bedroom', 0.2, 'garden', 0.5, 'run');
    expect(run.durationMs).toBeLessThan(walk.durationMs);
  });

  it('interpole la position et change de pièce en route', () => {
    const departAt = new Date(0).toISOString();
    const plan = planTravel('bedroom', 0.5, 'kitchen', 0.5, 'walk');
    const activity = {
      roomId: 'kitchen' as const,
      x: 0.5,
      travel: { fromRoom: 'bedroom' as const, fromX: 0.5, departAt, arriveAt: new Date(plan.durationMs).toISOString(), mode: 'walk' as const },
    };
    expect(positionAt(activity, 0).roomId).toBe('bedroom');
    const mid = positionAt(activity, plan.durationMs / 2);
    expect(mid.roomId).toBe('living');
    expect(mid.moving).toBe(true);
    expect(mid.facing).toBe(1);
    const end = positionAt(activity, plan.durationMs + 1);
    expect(end).toMatchObject({ roomId: 'kitchen', x: 0.5, moving: false });
  });
});
