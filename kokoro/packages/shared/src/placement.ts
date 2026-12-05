import type { ItemDef } from './catalog/items.ts';
import { ROOMS, type RoomSlot, type SlotSize } from './catalog/rooms.ts';
import type { RoomId } from './types.ts';

const SIZE_RANK: Record<SlotSize, number> = { small: 0, medium: 1, large: 2 };

/** Un emplacement peut-il accueillir cet objet ? (règle partagée par le serveur et l'interface) */
export function slotAccepts(slot: RoomSlot, item: ItemDef, roomId: RoomId): boolean {
  if (slot.fixedItemId || item.fixed) return false;
  if (!item.rooms.includes(roomId)) return false;
  return slot.mount === item.mount && SIZE_RANK[slot.size] >= SIZE_RANK[item.size];
}

export function findSlot(roomId: RoomId, slotId: string): RoomSlot | undefined {
  return ROOMS[roomId].slots.find((s) => s.id === slotId);
}
