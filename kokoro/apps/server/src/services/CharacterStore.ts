import { randomUUID } from 'node:crypto';
import { ACTIVITIES, type Emotions, getItem, type Interests, ROOM_LIST, type RoomDef, type RoomId, STARTER_PLACEMENTS, type Traits } from '@kokoro/shared';
import type { MemoryEngine, Tx } from '../AI/MemoryEngine.ts';
import type { Db } from '../db.ts';
import type { Character, Prisma, Relationship, User } from '../generated/prisma/client.ts';
import type { Pronoun } from '../lib/grammar.ts';
import { emptyFlags, type Habits, type SimActivity, type SimEvent, type SimFlags, type SimObject, type SimState } from '../simulation/types.ts';
import { readSettings } from './AuthService.ts';

/**
 * Passage entre l'état de simulation (objet en mémoire, pur) et la base de données.
 * La sauvegarde est transactionnelle et protégée par un verrou optimiste (`simVersion`) :
 * deux sauvegardes concurrentes ne peuvent pas s'écraser silencieusement.
 */

/** Partie de l'état qui n'a pas de colonne dédiée. */
interface StoredSim {
  v: 1;
  flags: SimFlags;
  anchorAt: number;
  activity: SimActivity;
}

export interface LoadedCharacter {
  character: Character & { relationship: Relationship | null };
  user: User;
  state: SimState;
  /** Clé de pièce → identifiant de ligne `rooms`. */
  roomIds: Record<RoomId, string>;
  /** Objets tels que lus en base, pour calculer les différences à sauvegarder. */
  loadedObjects: Map<string, SimObject>;
}

export class VersionConflictError extends Error {
  constructor() {
    super('Le personnage a été modifié en parallèle');
    this.name = 'VersionConflictError';
  }
}

const asJson = (value: unknown): Prisma.InputJsonValue => value as Prisma.InputJsonValue;

export class CharacterStore {
  constructor(
    private readonly db: Db,
    private readonly memory: MemoryEngine,
  ) {}

  async load(characterId: string, userPresent: boolean): Promise<LoadedCharacter> {
    const query = {
      where: { id: characterId },
      include: {
        personality: true,
        emotionalState: true,
        needs: true,
        relationship: true,
        user: true,
        world: { include: { rooms: { include: { objects: true } } } },
      },
    } as const;
    let character = await this.db.character.findUniqueOrThrow(query);
    if (character.world && (await this.addMissingRooms(character.world.id, character.world.rooms))) {
      character = await this.db.character.findUniqueOrThrow(query);
    }
    const { personality, emotionalState, needs, world, user } = character;
    if (!personality || !emotionalState || !needs || !world) throw new Error(`Personnage incomplet en base : ${characterId}`);
    const stored = character.simState as unknown as StoredSim;
    const identity = character.identity as { pronoun: Pronoun };

    const roomIds = {} as Record<RoomId, string>;
    const objects: SimObject[] = [];
    for (const room of world.rooms) {
      roomIds[room.key as RoomId] = room.id;
      for (const o of room.objects) {
        objects.push({
          id: o.id,
          itemId: o.itemId,
          roomId: room.key as RoomId,
          slotId: o.slotId,
          usesLeft: o.usesLeft,
          timesUsed: o.timesUsed,
          giftedAt: o.giftedAt?.getTime() ?? null,
        });
      }
    }
    objects.sort((a, b) => a.id.localeCompare(b.id));

    const traits: Traits = {
      shyness: personality.shyness,
      curiosity: personality.curiosity,
      kindness: personality.kindness,
      humor: personality.humor,
      energy: personality.energy,
      sociability: personality.sociability,
      creativity: personality.creativity,
      sensitivity: personality.sensitivity,
    };
    const emotions: Emotions = {
      joy: emotionalState.joy,
      sadness: emotionalState.sadness,
      loneliness: emotionalState.loneliness,
      excitement: emotionalState.excitement,
      fatigue: emotionalState.fatigue,
      curiosity: emotionalState.curiosity,
      frustration: emotionalState.frustration,
      serenity: emotionalState.serenity,
    };
    const state: SimState = {
      seed: character.seed,
      rngCounter: character.rngCounter,
      pronoun: identity.pronoun,
      timezone: readSettings(user.settings).timezone,
      traits,
      baselineTraits: personality.baseline as unknown as Traits,
      emotions,
      needs: { hunger: needs.hunger, thirst: needs.thirst, energy: needs.energy, fun: needs.fun, social: needs.social },
      interests: character.interests as unknown as Interests,
      habits: character.habits as unknown as Habits,
      flags: { ...emptyFlags(), ...stored.flags },
      activity: stored.activity,
      anchorAt: stored.anchorAt,
      lastSimulatedAt: character.lastSimulatedAt.getTime(),
      objects,
      userPresent,
      affection: character.relationship?.affection ?? 5,
    };
    return { character, user, state, roomIds, loadedObjects: new Map(objects.map((o) => [o.id, { ...o }])) };
  }

  /**
   * Pièces ajoutées après la création du monde (l'atelier) : créées une seule fois, avec leurs
   * meubles de départ. N'efface ni ne déplace rien. La contrainte unique (worldId, key) protège
   * contre deux chargements simultanés : le second échoue sans effet et relit la pièce créée.
   */
  private async addMissingRooms(worldId: string, rooms: { key: string }[]): Promise<boolean> {
    const present = new Set(rooms.map((r) => r.key));
    const missing = ROOM_LIST.filter((room) => !present.has(room.id));
    for (const room of missing) {
      try {
        await this.db.room.create({ data: { worldId, ...starterRoom(room) } });
      } catch (error) {
        if ((error as { code?: string }).code !== 'P2002') throw error;
      }
    }
    return missing.length > 0;
  }

  /**
   * Sauvegarde l'état et les conséquences des événements (historique, souvenirs, journal).
   * Échoue avec VersionConflictError si le personnage a été sauvegardé entre-temps.
   */
  async persist(loaded: LoadedCharacter, state: SimState, events: SimEvent[], extra?: (tx: Tx) => Promise<void>): Promise<SimState> {
    const next = structuredClone(state);
    const characterId = loaded.character.id;
    await this.db.$transaction(
      async (tx) => {
        await this.writeActivities(tx, characterId, next, events);
        await this.writeObjects(tx, loaded, next);
        await this.writeEventConsequences(tx, characterId, events);

        const storedSim: StoredSim = { v: 1, flags: next.flags, anchorAt: next.anchorAt, activity: next.activity };
        const { count } = await tx.character.updateMany({
          where: { id: characterId, simVersion: loaded.character.simVersion },
          data: {
            rngCounter: next.rngCounter,
            interests: asJson(next.interests),
            habits: asJson(next.habits),
            simState: asJson(storedSim),
            lastSimulatedAt: new Date(next.lastSimulatedAt),
            simVersion: { increment: 1 },
          },
        });
        if (count === 0) throw new VersionConflictError();
        await tx.personality.update({ where: { characterId }, data: { ...next.traits } });
        await tx.emotionalState.update({ where: { characterId }, data: { ...next.emotions } });
        await tx.needs.update({ where: { characterId }, data: { ...next.needs } });
        if (extra) await extra(tx);
      },
      { timeout: 20_000 },
    );
    loaded.character.simVersion += 1;
    // La relation peut avoir été modifiée dans la transaction (cadeau, caresse…) : on la relit.
    if (extra) loaded.character.relationship = await this.db.relationship.findUnique({ where: { characterId } });
    loaded.loadedObjects = new Map(next.objects.map((o) => [o.id, { ...o }]));
    loaded.state = next;
    return next;
  }

  private async writeActivities(tx: Tx, characterId: string, state: SimState, events: SimEvent[]): Promise<void> {
    const completed = events.filter((e): e is Extract<SimEvent, { type: 'activity_completed' }> => e.type === 'activity_completed');
    const toCreate: Prisma.ActivityCreateManyInput[] = [];
    for (const e of completed) {
      const a = e.activity;
      if (a.id) {
        await tx.activity.updateMany({ where: { id: a.id, characterId }, data: { status: 'done', endedAt: new Date(e.at), endsAt: new Date(a.endsAt) } });
      } else if (a.kind !== 'idle' || e.minutes >= 1) {
        toCreate.push({
          characterId,
          kind: a.kind,
          roomId: a.roomId,
          objectId: a.objectId,
          x: a.x,
          travel: a.travel ? asJson(a.travel) : undefined,
          startedAt: new Date(a.startedAt),
          endsAt: new Date(a.endsAt),
          endedAt: new Date(e.at),
          status: 'done',
        });
      }
    }
    if (toCreate.length > 0) await tx.activity.createMany({ data: toCreate });

    if (!state.activity.id) {
      state.activity.id = randomUUID();
      const a = state.activity;
      await tx.activity.create({
        data: {
          id: a.id ?? undefined,
          characterId,
          kind: a.kind,
          roomId: a.roomId,
          objectId: a.objectId,
          x: a.x,
          travel: a.travel ? asJson(a.travel) : undefined,
          startedAt: new Date(a.startedAt),
          endsAt: new Date(a.endsAt),
        },
      });
    }
    // Toute autre activité restée « en cours » (interruption, longue absence) est clôturée.
    await tx.activity.updateMany({
      where: { characterId, status: 'active', id: { not: state.activity.id ?? '' } },
      data: { status: 'interrupted', endedAt: new Date(state.anchorAt) },
    });
  }

  private async writeObjects(tx: Tx, loaded: LoadedCharacter, state: SimState): Promise<void> {
    const current = new Map(state.objects.map((o) => [o.id, o]));
    const removed = [...loaded.loadedObjects.keys()].filter((id) => !current.has(id));
    if (removed.length > 0) await tx.worldObject.deleteMany({ where: { id: { in: removed } } });
    for (const o of state.objects) {
      const before = loaded.loadedObjects.get(o.id);
      const roomId = loaded.roomIds[o.roomId];
      if (!before) {
        await tx.worldObject.create({
          data: {
            id: o.id,
            roomId,
            itemId: o.itemId,
            slotId: o.slotId,
            usesLeft: o.usesLeft,
            timesUsed: o.timesUsed,
            giftedAt: o.giftedAt ? new Date(o.giftedAt) : null,
          },
        });
      } else if (before.usesLeft !== o.usesLeft || before.timesUsed !== o.timesUsed || before.slotId !== o.slotId || before.roomId !== o.roomId) {
        await tx.worldObject.update({ where: { id: o.id }, data: { roomId, slotId: o.slotId, usesLeft: o.usesLeft, timesUsed: o.timesUsed } });
      }
    }
  }

  private async writeEventConsequences(tx: Tx, characterId: string, events: SimEvent[]): Promise<void> {
    const journal: Prisma.EventCreateManyInput[] = [];
    const artworks: Prisma.ArtworkCreateManyInput[] = [];
    for (const e of events) {
      if (e.type === 'activity_completed' && e.artwork) {
        artworks.push({
          characterId,
          subject: e.artwork.subject,
          seed: e.artwork.seed,
          title: e.artwork.title,
          itemId: e.itemId,
          startedAt: new Date(e.activity.startedAt),
          createdAt: new Date(e.at),
        });
      }
      if (e.type === 'activity_completed' && e.memory) {
        const def = ACTIVITIES[e.activity.kind];
        await this.memory.store(
          characterId,
          {
            type: 'episodic',
            kind: 'activity',
            content: e.memory,
            importance: e.importance,
            valence: 0.3,
            tags: [e.activity.kind, ...(def.interest ? [def.interest] : [])],
            occurredAt: new Date(e.at),
          },
          tx,
        );
      } else if (e.type === 'passion_discovered') {
        journal.push({ characterId, type: 'passion_discovered', payload: { interest: e.interest }, importance: 0.8, occurredAt: new Date(e.at) });
        await this.memory.store(
          characterId,
          {
            type: 'personal',
            kind: 'passion',
            content: PASSION_MEMORY[e.interest],
            importance: 0.85,
            valence: 0.7,
            tags: [e.interest, 'passion'],
            occurredAt: new Date(e.at),
            dedupeKey: `passion:${e.interest}`,
          },
          tx,
        );
      } else if (e.type === 'object_depleted') {
        journal.push({
          characterId,
          type: 'object_depleted',
          payload: { itemId: e.itemId, itemName: getItem(e.itemId).name },
          importance: 0.2,
          occurredAt: new Date(e.at),
        });
      }
    }
    if (journal.length > 0) await tx.event.createMany({ data: journal });
    // Une seule œuvre par dessin : la contrainte (characterId, startedAt) rend l'écriture idempotente.
    if (artworks.length > 0) await tx.artwork.createMany({ data: artworks, skipDuplicates: true });
  }
}

const PASSION_MEMORY: Record<keyof Interests, string> = {
  reading: 'Je me suis découvert une vraie passion pour la lecture. Les histoires me font voyager.',
  drawing: 'Le dessin est devenu une passion : je pourrais dessiner pendant des heures.',
  nature: 'Je me sens profondément bien au jardin : la nature est devenue ma passion.',
  music: "La musique me fait vibrer : c'est devenu une passion.",
  cooking: "J'adore cuisiner, c'est devenu une vraie passion !",
  games: 'Jouer est devenu une passion, je ne me lasse pas des parties de ballon.',
  stars: 'Les étoiles me fascinent : je pourrais les contempler toute la nuit.',
};

/** Données de création d'une pièce neuve : thème par défaut et meubles de départ. */
export function starterRoom(room: RoomDef) {
  return {
    key: room.id,
    wallpaper: room.defaultWallpaper,
    floor: room.defaultFloor,
    objects: {
      create: STARTER_PLACEMENTS.filter((p) => room.slots.some((s) => s.id === p.slotId)).map((p) => ({
        id: randomUUID(),
        itemId: p.itemId,
        slotId: p.slotId,
        usesLeft: getItem(p.itemId).uses,
      })),
    },
  };
}

export function newObjectId(): string {
  return randomUUID();
}
