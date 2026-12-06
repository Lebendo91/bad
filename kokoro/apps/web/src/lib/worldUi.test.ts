import { ROOMS, type WorldView } from '@kokoro/shared';
import { describe, expect, it } from 'vitest';
import { findObject, freeSlotsFor } from './worldUi.ts';

const world: WorldView = {
  rooms: [
    {
      id: 'living',
      name: 'Salon',
      wallpaper: 'cream_stripes',
      floor: 'wood_warm',
      objects: [
        { id: 'o-sofa', itemId: 'sofa', roomId: 'living', slotId: 'l-sofa', usesLeft: null, gifted: false },
        { id: 'o-radio', itemId: 'radio', roomId: 'living', slotId: 'l-floor1', usesLeft: null, gifted: false },
      ],
      stored: [{ id: 'o-cake', itemId: 'strawberry_cake', roomId: 'living', usesLeft: 2, gifted: true }],
    },
  ],
  artworks: [],
};

describe('freeSlotsFor', () => {
  it('ne propose que des emplacements libres et compatibles', () => {
    const slots = freeSlotsFor(world, 'living', 'house_plant');
    expect(slots.length).toBeGreaterThan(0);
    expect(slots).not.toContain('l-floor1');
    expect(slots).not.toContain('l-sofa');
    for (const id of slots) expect(ROOMS.living.slots.find((s) => s.id === id)?.mount).toBe('floor');
  });

  it("compte l'emplacement de l'objet déplacé comme libre", () => {
    expect(freeSlotsFor(world, 'living', 'radio', 'o-radio')).toContain('l-floor1');
  });

  it('refuse un objet qui ne va pas dans la pièce ou inconnu', () => {
    expect(freeSlotsFor(world, 'living', 'fridge')).toEqual([]);
    expect(freeSlotsFor(world, 'living', 'nope')).toEqual([]);
  });
});

describe('findObject', () => {
  it('trouve les objets posés et rangés', () => {
    expect(findObject(world, 'o-radio')?.itemId).toBe('radio');
    expect(findObject(world, 'o-cake')?.itemId).toBe('strawberry_cake');
    expect(findObject(world, 'x')).toBeUndefined();
  });
});
