import { describe, expect, it } from 'vitest';
import { localHour } from '../src/lib/clock.ts';
import { advance, interrupt, MAX_DETAILED_CATCHUP_MS, snapshot } from '../src/simulation/SimulationEngine.ts';
import type { SimEvent } from '../src/simulation/types.ts';
import { makeState, T0, TRAITS_BALANCED } from './support/fixtures.ts';

const HOUR = 3_600_000;
const completed = (events: SimEvent[]) => events.filter((e) => e.type === 'activity_completed');

describe('SimulationEngine', () => {
  it('est déterministe : même état + même instant = même résultat', () => {
    const a = advance(makeState(), T0 + 30 * HOUR);
    const b = advance(makeState(), T0 + 30 * HOUR);
    expect(a.state).toEqual(b.state);
    expect(a.events.length).toBe(b.events.length);
  });

  it('donne le même état final que l\'on calcule d\'un coup ou par petits pas (rattrapage cohérent)', () => {
    const oneShot = advance(makeState(), T0 + 12 * HOUR).state;
    let stepped = makeState();
    for (let t = T0 + 600_000; t <= T0 + 12 * HOUR; t += 600_000) stepped = advance(stepped, t).state;
    expect(stepped).toEqual(oneShot);
  });

  it('prend soin de ses besoins sur trois jours sans intervention', () => {
    let state = makeState();
    let minHunger = 100;
    let minThirst = 100;
    let minEnergy = 100;
    for (let t = T0; t <= T0 + 72 * HOUR; t += HOUR) {
      state = advance(state, t).state;
      const { needs } = snapshot(state, t);
      minHunger = Math.min(minHunger, needs.hunger);
      minThirst = Math.min(minThirst, needs.thirst);
      minEnergy = Math.min(minEnergy, needs.energy);
    }
    expect(minHunger).toBeGreaterThan(15);
    expect(minThirst).toBeGreaterThan(15);
    expect(minEnergy).toBeGreaterThan(5);
  });

  it('dort la nuit et vit le jour', () => {
    const night = advance(makeState(), Date.parse('2026-06-02T01:30:00Z')).state; // 3h30 à Paris
    expect(night.activity.kind).toBe('sleep');
    expect(night.activity.roomId).toBe('bedroom');
    const day = advance(makeState(), Date.parse('2026-06-02T12:00:00Z')).state; // 14h à Paris
    expect(day.activity.kind).not.toBe('sleep');
  });

  it('varie ses activités et construit des habitudes', () => {
    const { state, events } = advance(makeState(), T0 + 48 * HOUR);
    const kinds = new Set(completed(events).map((e) => (e.type === 'activity_completed' ? e.activity.kind : '')));
    expect(kinds.size).toBeGreaterThanOrEqual(6);
    expect(Object.keys(state.habits).length).toBeGreaterThanOrEqual(6);
  });

  it('laisse quelques souvenirs personnels, pas un par activité', () => {
    const { events } = advance(makeState(), T0 + 24 * HOUR);
    const all = completed(events);
    const memorable = all.filter((e) => e.type === 'activity_completed' && e.memory);
    expect(memorable.length).toBeGreaterThan(0);
    expect(memorable.length).toBeLessThan(all.length / 2);
  });

  it('a faim → va manger en priorité', () => {
    let eats = 0;
    for (let seed = 1; seed <= 20; seed++) {
      const s = makeState({ seed, needs: { hunger: 8, thirst: 80, energy: 80, fun: 60, social: 60 } });
      const { state } = advance(s, T0 + 1000);
      if (state.activity.kind === 'eat' || state.activity.kind === 'cook') eats++;
    }
    expect(eats).toBeGreaterThanOrEqual(15);
  });

  it('court quand un besoin est urgent', () => {
    const s = makeState({ needs: { hunger: 5, thirst: 80, energy: 80, fun: 60, social: 60 } });
    const { state } = advance(s, T0 + 1000);
    expect(state.activity.travel?.mode).toBe('run');
  });

  it('peut être interrompu pour une activité imposée (ex. déguster un cadeau)', () => {
    const base = advance(makeState(), T0 + 2 * HOUR).state;
    base.objects.push({ id: 'cake', itemId: 'strawberry_cake', roomId: 'kitchen', slotId: 'k-floor1', usesLeft: 1, timesUsed: 0, giftedAt: T0 + 2 * HOUR });
    const { state, events } = interrupt(base, T0 + 2 * HOUR + 1000, { kind: 'eat', objectId: 'cake' });
    expect(state.activity.kind).toBe('eat');
    expect(state.activity.objectId).toBe('cake');
    const after = advance(state, state.activity.endsAt + 1000);
    expect(after.state.objects.find((o) => o.id === 'cake')).toBeUndefined();
    expect(after.events.some((e) => e.type === 'object_depleted' && e.objectId === 'cake')).toBe(true);
    expect(events.length).toBeGreaterThan(0);
  });

  it('rattrape une absence de 30 jours rapidement, en ne détaillant que la dernière semaine', () => {
    const started = performance.now();
    const { state, skippedMs, events } = advance(makeState(), T0 + 30 * 24 * HOUR);
    const elapsed = performance.now() - started;
    expect(elapsed).toBeLessThan(2000);
    expect(skippedMs).toBe(30 * 24 * HOUR - MAX_DETAILED_CATCHUP_MS);
    expect(state.lastSimulatedAt).toBe(T0 + 30 * 24 * HOUR);
    expect(completed(events).length).toBeGreaterThan(100);
    // Une longue absence rend un peu plus timide (dérive bornée de la personnalité).
    expect(state.traits.shyness).toBeGreaterThan(makeState().traits.shyness);
  });

  it('respecte le fuseau horaire de l\'utilisateur', () => {
    const tokyo = advance(makeState({ timezone: 'Asia/Tokyo' }), Date.parse('2026-06-02T18:30:00Z')).state; // 3h30 à Tokyo
    expect(localHour(Date.parse('2026-06-02T18:30:00Z'), 'Asia/Tokyo')).toBeCloseTo(3.5);
    expect(tokyo.activity.kind).toBe('sleep');
  });
});

describe('Cohérence des siestes', () => {
  it("ne fait pas la sieste avec une énergie élevée, même avec un tempérament calme", () => {
    const calm = { ...TRAITS_BALANCED, energy: 0.05 };
    for (let seed = 1; seed <= 40; seed++) {
      const state = makeState({ seed, traits: calm, baselineTraits: calm, needs: { hunger: 85, thirst: 85, energy: 90, fun: 70, social: 60 } });
      const { events } = advance(state, T0 + 1);
      const started = events.find((e) => e.type === 'activity_started');
      expect(started?.type === 'activity_started' && started.activity.kind).not.toBe('nap');
    }
  });
});
