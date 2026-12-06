import { ACTIVITY_KINDS, type ActionResult, type BubbleView, ROOM_IDS } from '@kokoro/shared';
import type { FastifyInstance } from 'fastify';
import { z } from 'zod';
import type { GiftReactionCategory } from '../../AI/EmotionEngine.ts';
import type { AppContext } from '../../context.ts';
import type { User } from '../../generated/prisma/client.ts';
import { agree, type Pronoun } from '../../lib/grammar.ts';
import type { LoadedCharacter } from '../../services/CharacterStore.ts';
import { toCharacterView } from '../../services/views.ts';
import { parse } from '../errors.ts';
import { requireUser } from '../session.ts';

const ItemId = z.string().min(1).max(40);
const RoomId = z.enum(ROOM_IDS);
const SlotId = z.string().min(1).max(20).nullable();
const BuyBody = z.object({ itemId: ItemId, quantity: z.number().int().min(1).max(10).default(1) }).strict();
const PlaceBody = z.object({ itemId: ItemId, roomId: RoomId, slotId: SlotId }).strict();
const MoveBody = z.object({ objectId: z.string().min(1).max(64), roomId: RoomId, slotId: SlotId }).strict();
const PickBody = z.object({ objectId: z.string().min(1).max(64) }).strict();
const DecorBody = z.object({ wallpaper: z.string().max(40).optional(), floor: z.string().max(40).optional() }).strict();
const GiftBody = z.object({ itemId: ItemId }).strict();
const InteractBody = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('pat') }).strict(),
  z.object({ kind: z.literal('suggest'), activity: z.enum(ACTIVITY_KINDS), objectId: z.string().min(1).max(64).optional() }).strict(),
]);

/** Réaction intérieure transmise au modèle, accordée selon le pronom du personnage. */
function giftFeeling(category: GiftReactionCategory, pronoun: Pronoun): string {
  const g = (m: string, f: string) => agree(pronoun, m, f);
  switch (category) {
    case 'delighted':
      return `tu es ${g('fou', 'folle')} de joie, ça te plaît énormément`;
    case 'happy':
      return 'ça te fait vraiment plaisir';
    case 'shy':
      return `tu es très ${g('touché', 'touchée')} mais ${g('intimidé', 'intimidée')}, tu rougis`;
    case 'lukewarm':
      return `tu ne sais pas trop quoi en penser, ce n'est pas trop ton truc, mais tu restes ${g('poli', 'polie')}`;
  }
}

export async function worldRoutes(app: FastifyInstance, ctx: AppContext): Promise<void> {
  const { characters, world, interactions } = ctx;

  /** État complet après une action : le client remplace son état local par celui-ci. */
  async function actionResult(user: User, characterId: string, bubble: BubbleView | null, loaded?: LoadedCharacter): Promise<ActionResult> {
    const current = loaded ?? (await characters.sync(characterId));
    const [worldView, inventory, account] = await Promise.all([
      world.world(characterId),
      world.inventory(user.id),
      ctx.db.user.findUniqueOrThrow({ where: { id: user.id }, select: { stars: true } }),
    ]);
    return { character: toCharacterView(current, ctx.clock.now()), world: worldView, inventory, stars: account.stars, bubble };
  }

  app.get('/api/world', async (request) => {
    const user = requireUser(request);
    const id = await characters.requireIdForUser(user.id);
    return { world: await world.world(id) };
  });

  app.get('/api/inventory', async (request) => {
    const user = requireUser(request);
    const account = await ctx.db.user.findUniqueOrThrow({ where: { id: user.id }, select: { stars: true } });
    return { inventory: await world.inventory(user.id), stars: account.stars };
  });

  app.get('/api/shop', async (request) => {
    const user = requireUser(request);
    const id = await characters.requireIdForUser(user.id);
    return { items: await world.shop(user.id, id) };
  });

  app.post('/api/shop/buy', async (request) => {
    const user = requireUser(request);
    const body = parse(BuyBody, request.body);
    const id = await characters.requireIdForUser(user.id);
    const { stars } = await world.buy(user, id, body.itemId, body.quantity);
    return { stars, inventory: await world.inventory(user.id) };
  });

  app.post('/api/world/place', async (request) => {
    const user = requireUser(request);
    const body = parse(PlaceBody, request.body);
    const id = await characters.requireIdForUser(user.id);
    await world.place(user, id, body);
    return actionResult(user, id, null);
  });

  app.post('/api/world/move', async (request) => {
    const user = requireUser(request);
    const body = parse(MoveBody, request.body);
    const id = await characters.requireIdForUser(user.id);
    await world.move(id, body);
    return actionResult(user, id, null);
  });

  app.post('/api/world/pickup', async (request) => {
    const user = requireUser(request);
    const body = parse(PickBody, request.body);
    const id = await characters.requireIdForUser(user.id);
    await world.pickUp(user, id, body.objectId);
    return actionResult(user, id, null);
  });

  app.patch('/api/world/rooms/:roomId', async (request) => {
    const user = requireUser(request);
    const { roomId } = parse(z.object({ roomId: RoomId }), request.params);
    const body = parse(DecorBody, request.body);
    const id = await characters.requireIdForUser(user.id);
    await world.decorate(id, roomId, body);
    return actionResult(user, id, null);
  });

  app.post('/api/character/gift', async (request) => {
    const user = requireUser(request);
    const body = parse(GiftBody, request.body);
    const id = await characters.requireIdForUser(user.id);
    const outcome = await interactions.gift(user, id, body.itemId);
    const situation = outcome.sleeping
      ? `Tu dors. ${user.displayName} dépose doucement un cadeau près de toi : « ${outcome.item.name} ».`
      : `${user.displayName} vient de t'offrir un cadeau : « ${outcome.item.name} » (${outcome.item.description}). Ta réaction intérieure : ${giftFeeling(outcome.appraisal.category, outcome.loaded.state.pronoun)}.`;
    const bubble = outcome.sleeping ? outcome.bubble : await ctx.conversation.react(user, outcome.loaded, situation, outcome.bubble);
    return actionResult(user, id, bubble, outcome.loaded);
  });

  app.post('/api/character/interact', async (request) => {
    const user = requireUser(request);
    const body = parse(InteractBody, request.body);
    const id = await characters.requireIdForUser(user.id);
    const outcome = body.kind === 'pat' ? await interactions.pat(id) : await interactions.suggest(id, body.activity, body.objectId);
    return actionResult(user, id, outcome.bubble, outcome.loaded);
  });
}
