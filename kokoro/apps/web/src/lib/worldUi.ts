import { ITEMS, ROOMS, type RoomId, slotAccepts, type WorldView } from '@kokoro/shared';
import { create } from 'zustand';

/** En mode décoration : objet de l'inventaire à poser, ou objet de la scène à déplacer. */
export type DecorSelection = { kind: 'item'; itemId: string } | { kind: 'object'; objectId: string } | null;

interface WorldUiState {
  /** Pièce demandée : `follow` suit le personnage d'une pièce à l'autre. */
  target: RoomId | 'follow';
  /** Pièce réellement affichée (donnée par le moteur de rendu). */
  viewed: RoomId;
  decorMode: boolean;
  selection: DecorSelection;
  /** Objet touché hors décoration : petite fiche avec les activités possibles. */
  inspected: { objectId: string; x: number; y: number } | null;
  showRoom(target: RoomId | 'follow'): void;
  setViewed(room: RoomId): void;
  setDecorMode(enabled: boolean): void;
  select(selection: DecorSelection): void;
  inspect(inspected: WorldUiState['inspected']): void;
  reset(): void;
}

const INITIAL = { target: 'follow' as const, viewed: 'bedroom' as const, decorMode: false, selection: null, inspected: null };

/** État d'interface du monde, partagé entre la scène, les onglets de pièces et le bac de décoration. */
export const useWorldUi = create<WorldUiState>((set) => ({
  ...INITIAL,
  showRoom: (target) => set({ target, inspected: null }),
  setViewed: (viewed) => set({ viewed }),
  setDecorMode: (decorMode) => set({ decorMode, selection: null, inspected: null }),
  select: (selection) => set({ selection }),
  inspect: (inspected) => set({ inspected }),
  reset: () => set(INITIAL),
}));

/** Emplacements libres de la pièce qui conviennent à l'objet (`movingObjectId` : son propre emplacement compte comme libre). */
export function freeSlotsFor(world: WorldView, roomId: RoomId, itemId: string, movingObjectId?: string): string[] {
  const item = ITEMS[itemId];
  if (!item) return [];
  const room = world.rooms.find((r) => r.id === roomId);
  const taken = new Set(room?.objects.filter((o) => o.id !== movingObjectId).map((o) => o.slotId));
  return ROOMS[roomId].slots.filter((slot) => !taken.has(slot.id) && slotAccepts(slot, item, roomId)).map((slot) => slot.id);
}

export function findObject(world: WorldView | null, objectId: string) {
  for (const room of world?.rooms ?? []) {
    const found = room.objects.find((o) => o.id === objectId) ?? room.stored.find((o) => o.id === objectId);
    if (found) return found;
  }
  return undefined;
}
