import { randomUUID } from 'node:crypto';
import {
  findSlot,
  getItem,
  type InventoryItemView,
  ITEMS,
  ROOM_THEME_OPTIONS,
  type RoomId,
  relationshipLevel,
  type ShopItemView,
  slotAccepts,
  type WorldView,
} from '@kokoro/shared';
import type { Tx } from '../AI/MemoryEngine.ts';
import type { Db } from '../db.ts';
import type { User } from '../generated/prisma/client.ts';
import { HttpError } from '../http/errors.ts';
import { reanchor } from '../simulation/SimulationEngine.ts';
import type { SimObject, SimState } from '../simulation/types.ts';
import type { CharacterService } from './CharacterService.ts';
import { toWorldView } from './views.ts';

export const MAX_PURCHASE_QUANTITY = 10;
/** Créations envoyées avec le monde (affichées dans la scène). */
export const RECENT_ARTWORKS = 6;

/**
 * Monde, inventaire, boutique et décoration. Toute modification des objets passe par
 * CharacterService.mutate : la simulation voit immédiatement les objets ajoutés, déplacés ou rangés.
 */
export class WorldService {
  constructor(
    private readonly db: Db,
    private readonly characters: CharacterService,
  ) {}

  async world(characterId: string): Promise<WorldView> {
    const world = await this.db.world.findUniqueOrThrow({
      where: { characterId },
      include: { rooms: { include: { objects: { orderBy: { placedAt: 'asc' } } } } },
    });
    // Les dernières créations sont accrochées dans l'atelier (corde à dessins) ; la galerie montre le reste.
    const artworks = await this.db.artwork.findMany({ where: { characterId }, orderBy: { createdAt: 'desc' }, take: RECENT_ARTWORKS });
    return toWorldView(world.rooms, artworks);
  }

  async inventory(userId: string): Promise<InventoryItemView[]> {
    const items = await this.db.inventoryItem.findMany({ where: { userId, quantity: { gt: 0 } }, orderBy: { acquiredAt: 'asc' } });
    return items.map((i) => ({ id: i.id, itemId: i.itemId, quantity: i.quantity }));
  }

  async shop(userId: string, characterId: string): Promise<ShopItemView[]> {
    const level = await this.relationshipLevelOf(characterId);
    const owned = new Map((await this.inventory(userId)).map((i) => [i.itemId, i.quantity]));
    return Object.values(ITEMS)
      .filter((item) => item.price > 0)
      .sort((a, b) => a.unlockLevel - b.unlockLevel || a.price - b.price)
      .map((item) => ({
        itemId: item.id,
        price: item.price,
        unlockLevel: item.unlockLevel,
        unlocked: level >= item.unlockLevel,
        owned: owned.get(item.id) ?? 0,
      }));
  }

  /** Achat en étoiles : débit conditionnel (jamais de solde négatif, même en cas de requêtes simultanées). */
  async buy(user: User, characterId: string, itemId: string, quantity: number): Promise<{ stars: number }> {
    const item = ITEMS[itemId];
    if (!item || item.price <= 0) throw new HttpError(404, 'unknown_item', "Cet objet n'est pas en vente.");
    if (!Number.isInteger(quantity) || quantity < 1 || quantity > MAX_PURCHASE_QUANTITY) throw new HttpError(400, 'invalid_quantity', 'Quantité invalide.');
    if ((await this.relationshipLevelOf(characterId)) < item.unlockLevel)
      throw new HttpError(403, 'locked', 'Cet objet se débloque avec une relation plus forte.');
    const cost = item.price * quantity;
    return this.db.$transaction(async (tx) => {
      const { count } = await tx.user.updateMany({ where: { id: user.id, stars: { gte: cost } }, data: { stars: { decrement: cost } } });
      if (count === 0) throw new HttpError(402, 'not_enough_stars', "Tu n'as pas assez d'étoiles.");
      await tx.inventoryItem.upsert({
        where: { userId_itemId: { userId: user.id, itemId } },
        create: { userId: user.id, itemId, quantity },
        update: { quantity: { increment: quantity } },
      });
      const updated = await tx.user.findUniqueOrThrow({ where: { id: user.id }, select: { stars: true } });
      return { stars: updated.stars };
    });
  }

  /** Pose un objet de l'inventaire dans une pièce (sur un emplacement, ou rangé si `slotId` est null). */
  async place(user: User, characterId: string, input: { itemId: string; roomId: RoomId; slotId: string | null }): Promise<void> {
    const item = ITEMS[input.itemId];
    if (!item) throw new HttpError(404, 'unknown_item', 'Objet inconnu.');
    await this.requireInventory(user.id, input.itemId);
    await this.characters.mutate(characterId, async (loaded, now) => {
      const state = reanchor(loaded.state, now);
      this.assertPlacement(state, input.itemId, input.roomId, input.slotId, null);
      state.objects = [
        ...state.objects,
        { id: randomUUID(), itemId: input.itemId, roomId: input.roomId, slotId: input.slotId, usesLeft: item.uses, timesUsed: 0, giftedAt: null },
      ];
      return { state, events: [], result: undefined, extra: (tx) => consumeInventory(tx, user.id, input.itemId) };
    });
  }

  async move(characterId: string, input: { objectId: string; roomId: RoomId; slotId: string | null }): Promise<void> {
    await this.characters.mutate(characterId, async (loaded, now) => {
      const state = reanchor(loaded.state, now);
      const obj = this.requireMovable(state, input.objectId);
      this.assertPlacement(state, obj.itemId, input.roomId, input.slotId, obj.id);
      if (state.activity.objectId === obj.id && (obj.roomId !== input.roomId || obj.slotId !== input.slotId)) {
        throw new HttpError(409, 'in_use', "Ton compagnon est en train de l'utiliser.");
      }
      state.objects = state.objects.map((o) => (o.id === obj.id ? { ...o, roomId: input.roomId, slotId: input.slotId } : o));
      return { state, events: [], result: undefined };
    });
  }

  /** Reprend un objet posé par l'utilisateur dans l'inventaire (les cadeaux appartiennent au personnage). */
  async pickUp(user: User, characterId: string, objectId: string): Promise<void> {
    await this.characters.mutate(characterId, async (loaded, now) => {
      const state = reanchor(loaded.state, now);
      const obj = this.requireMovable(state, objectId);
      if (obj.giftedAt !== null) throw new HttpError(409, 'gifted', "C'est un cadeau : il appartient à ton compagnon désormais.");
      if (state.activity.objectId === obj.id) throw new HttpError(409, 'in_use', "Ton compagnon est en train de l'utiliser.");
      if (obj.usesLeft !== null && obj.usesLeft < (getItem(obj.itemId).uses ?? 0)) throw new HttpError(409, 'used', 'Cet objet a déjà servi : il reste ici.');
      state.objects = state.objects.filter((o) => o.id !== obj.id);
      return {
        state,
        events: [],
        result: undefined,
        extra: async (tx) => {
          await tx.inventoryItem.upsert({
            where: { userId_itemId: { userId: user.id, itemId: obj.itemId } },
            create: { userId: user.id, itemId: obj.itemId, quantity: 1 },
            update: { quantity: { increment: 1 } },
          });
        },
      };
    });
  }

  async decorate(characterId: string, roomId: RoomId, input: { wallpaper?: string; floor?: string }): Promise<void> {
    const options = ROOM_THEME_OPTIONS[roomId];
    if (input.wallpaper && !options.wallpapers.includes(input.wallpaper))
      throw new HttpError(400, 'invalid_theme', 'Papier peint indisponible pour cette pièce.');
    if (input.floor && !options.floors.includes(input.floor)) throw new HttpError(400, 'invalid_theme', 'Sol indisponible pour cette pièce.');
    const world = await this.db.world.findUniqueOrThrow({ where: { characterId }, select: { id: true } });
    await this.db.room.update({
      where: { worldId_key: { worldId: world.id, key: roomId } },
      data: { ...(input.wallpaper ? { wallpaper: input.wallpaper } : {}), ...(input.floor ? { floor: input.floor } : {}) },
    });
  }

  private assertPlacement(state: SimState, itemId: string, roomId: RoomId, slotId: string | null, movingId: string | null): void {
    const item = getItem(itemId);
    if (!item.rooms.includes(roomId)) throw new HttpError(400, 'wrong_room', `${item.name} ne va pas dans cette pièce.`);
    if (slotId === null) return;
    const slot = findSlot(roomId, slotId);
    if (!slot || !slotAccepts(slot, item, roomId)) throw new HttpError(400, 'wrong_slot', "Cet emplacement ne convient pas à l'objet.");
    if (state.objects.some((o) => o.slotId === slotId && o.roomId === roomId && o.id !== movingId))
      throw new HttpError(409, 'slot_taken', 'Cet emplacement est déjà occupé.');
  }

  private requireMovable(state: SimState, objectId: string): SimObject {
    const obj = state.objects.find((o) => o.id === objectId);
    if (!obj) throw new HttpError(404, 'not_found', 'Objet introuvable.');
    if (getItem(obj.itemId).fixed) throw new HttpError(409, 'fixed', 'Ce meuble ne se déplace pas.');
    return obj;
  }

  private async requireInventory(userId: string, itemId: string): Promise<void> {
    const owned = await this.db.inventoryItem.findUnique({ where: { userId_itemId: { userId, itemId } } });
    if (!owned || owned.quantity < 1) throw new HttpError(409, 'not_owned', "Tu n'as pas cet objet dans ton inventaire.");
  }

  private async relationshipLevelOf(characterId: string): Promise<number> {
    const rel = await this.db.relationship.findUnique({ where: { characterId } });
    return relationshipLevel(rel?.affection ?? 0, rel?.familiarity ?? 0);
  }
}

/** Retire un exemplaire de l'inventaire, dans la transaction ; échoue si le stock a disparu entre-temps. */
export async function consumeInventory(tx: Tx, userId: string, itemId: string): Promise<void> {
  const { count } = await tx.inventoryItem.updateMany({ where: { userId, itemId, quantity: { gte: 1 } }, data: { quantity: { decrement: 1 } } });
  if (count === 0) throw new HttpError(409, 'not_owned', "Tu n'as plus cet objet dans ton inventaire.");
  await tx.inventoryItem.deleteMany({ where: { userId, itemId, quantity: { lte: 0 } } });
}
