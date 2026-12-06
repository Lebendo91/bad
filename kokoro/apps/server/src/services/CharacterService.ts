import { randomInt, randomUUID } from 'node:crypto';
import { type Appearance, type CharacterView, ROOM_LIST, ROOMS, STARTER_INVENTORY } from '@kokoro/shared';
import { applyEmotionDeltas, baselineEmotions } from '../AI/EmotionEngine.ts';
import type { MemoryEngine, Tx } from '../AI/MemoryEngine.ts';
import { generateCharacter } from '../AI/PersonalityEngine.ts';
import type { Db } from '../db.ts';
import type { Prisma, User } from '../generated/prisma/client.ts';
import { HttpError } from '../http/errors.ts';
import type { Clock } from '../lib/clock.ts';
import { agree, type Pronoun } from '../lib/grammar.ts';
import { advance, reanchor } from '../simulation/SimulationEngine.ts';
import { emptyFlags, type SimActivity, type SimEvent, type SimState } from '../simulation/types.ts';
import { type CharacterStore, type LoadedCharacter, starterRoom, VersionConflictError } from './CharacterStore.ts';
import type { PresenceTracker } from './PresenceTracker.ts';
import type { SpontaneousService } from './SpontaneousService.ts';
import { toCharacterView } from './views.ts';

export interface Mutation<T> {
  state: SimState;
  events: SimEvent[];
  result: T;
  /** Écritures supplémentaires dans la même transaction que la sauvegarde de l'état. */
  extra?: (tx: Tx) => Promise<void>;
}

export type SyncListener = (characterId: string, loaded: LoadedCharacter, events: SimEvent[]) => void;

const asJson = (value: unknown): Prisma.InputJsonValue => value as Prisma.InputJsonValue;
const NAME_PATTERN = /^[\p{L}\p{M}][\p{L}\p{M}' -]{0,19}$/u;

/**
 * Cycle de vie du personnage : adoption (œuf), éclosion, puis chaque accès fait avancer la
 * simulation jusqu'à « maintenant » avant de lire ou de modifier l'état. Les opérations sur un
 * même personnage sont sérialisées dans le processus, et protégées en base par un verrou optimiste.
 */
export class CharacterService {
  private readonly locks = new Map<string, Promise<unknown>>();
  private readonly listeners: SyncListener[] = [];

  constructor(
    private readonly db: Db,
    private readonly clock: Clock,
    private readonly store: CharacterStore,
    private readonly memory: MemoryEngine,
    private readonly presence: PresenceTracker,
    private readonly spontaneous?: SpontaneousService,
  ) {}

  /** L'utilisateur est là : utilisé pour la simulation (présence) et le calcul des absences. */
  async markSeen(characterId: string): Promise<void> {
    this.presence.touch(characterId);
    const now = this.clock.now();
    // Écriture limitée à une par minute : suffisant pour mesurer une absence.
    await this.db.relationship.updateMany({
      where: { characterId, OR: [{ lastVisitAt: null }, { lastVisitAt: { lt: new Date(now - 60_000) } }] },
      data: { lastVisitAt: new Date(now) },
    });
  }

  /** Abonnement aux évolutions (diffusion temps réel, notifications…). */
  onSync(listener: SyncListener): void {
    this.listeners.push(listener);
  }

  async findIdForUser(userId: string): Promise<string | null> {
    const c = await this.db.character.findFirst({ where: { userId }, orderBy: { createdAt: 'desc' }, select: { id: true } });
    return c?.id ?? null;
  }

  async requireIdForUser(userId: string): Promise<string> {
    const id = await this.findIdForUser(userId);
    if (!id) throw new HttpError(404, 'no_character', "Tu n'as pas encore de compagnon.");
    return id;
  }

  /** Crée l'œuf, le monde et l'inventaire de départ. Idempotent : renvoie l'œuf existant. */
  async adopt(user: User): Promise<string> {
    const existing = await this.findIdForUser(user.id);
    if (existing) return existing;
    const seed = randomInt(1, 2 ** 31 - 1);
    const gen = generateCharacter(seed);
    const now = this.clock.now();
    const placeholder: SimActivity = { id: null, kind: 'idle', roomId: 'bedroom', objectId: null, x: 0.5, travel: null, startedAt: now, endsAt: now };
    const id = randomUUID();
    await this.db.$transaction(async (tx) => {
      await tx.character.create({
        data: {
          id,
          userId: user.id,
          seed,
          rngCounter: gen.rngCounter,
          appearance: asJson(gen.appearance),
          identity: asJson(gen.identity),
          interests: asJson(gen.interests),
          habits: asJson({}),
          simState: asJson({ v: 1, flags: emptyFlags(), anchorAt: now, activity: placeholder }),
          lastSimulatedAt: new Date(now),
          personality: { create: { ...gen.traits, baseline: asJson(gen.traits) } },
          emotionalState: { create: baselineEmotions(gen.traits) },
          needs: { create: { hunger: 78, thirst: 82, energy: 88, fun: 70, social: 55 } },
          relationship: { create: {} },
          world: {
            create: {
              rooms: {
                create: ROOM_LIST.map(starterRoom),
              },
            },
          },
        },
      });
      for (const item of STARTER_INVENTORY) {
        await tx.inventoryItem.upsert({
          where: { userId_itemId: { userId: user.id, itemId: item.itemId } },
          create: { userId: user.id, itemId: item.itemId, quantity: item.quantity },
          update: {},
        });
      }
    });
    return id;
  }

  /** L'œuf éclot : le personnage reçoit son nom, son pronom, et commence à vivre. */
  async hatch(user: User, input: { name: string; pronoun?: Pronoun }): Promise<CharacterView> {
    const name = input.name.trim().replace(/\s+/g, ' ');
    if (!NAME_PATTERN.test(name)) throw new HttpError(400, 'invalid_name', 'Le prénom doit contenir 1 à 20 lettres (espaces, tirets et apostrophes acceptés).');
    const characterId = await this.requireIdForUser(user.id);
    return this.serialize(characterId, async () => {
      const character = await this.db.character.findUniqueOrThrow({ where: { id: characterId } });
      if (character.status !== 'egg') throw new HttpError(409, 'already_hatched', 'Ton compagnon est déjà né.');
      const gen = generateCharacter(character.seed, input.pronoun, name);
      const pronoun = gen.identity.pronoun;
      const now = this.clock.now();
      const bedX = ROOMS.bedroom.idleSpots[1] ?? 0.55;
      // Premier instant de vie : saluer la personne qui l'a fait éclore.
      const first: SimActivity = {
        id: null,
        kind: 'greet_user',
        roomId: 'bedroom',
        objectId: null,
        x: bedX,
        travel: null,
        startedAt: now,
        endsAt: now + 90_000,
      };
      const emotions = applyEmotionDeltas(baselineEmotions(gen.traits), { joy: 0.3, excitement: 0.35, curiosity: 0.3, loneliness: -0.2 }, gen.traits);
      await this.db.$transaction(async (tx) => {
        const { count } = await tx.character.updateMany({
          where: { id: characterId, status: 'egg', simVersion: character.simVersion },
          data: {
            status: 'alive',
            name,
            identity: asJson(gen.identity),
            bornAt: new Date(now),
            lastSimulatedAt: new Date(now),
            simState: asJson({ v: 1, flags: emptyFlags(), anchorAt: now, activity: first }),
            simVersion: { increment: 1 },
          },
        });
        if (count === 0) throw new HttpError(409, 'already_hatched', 'Ton compagnon est déjà né.');
        await tx.emotionalState.update({ where: { characterId }, data: emotions });
        await tx.relationship.update({ where: { characterId }, data: { firstMetAt: new Date(now), lastVisitAt: new Date(now), totalVisits: 1 } });
        await tx.event.create({ data: { characterId, type: 'birth', payload: { name }, importance: 1, occurredAt: new Date(now) } });
        await this.memory.store(
          characterId,
          {
            type: 'personal',
            kind: 'milestone',
            content: `Je suis ${agree(pronoun, 'né', 'née', 'né·e')} aujourd'hui et je m'appelle ${name}. La toute première personne que j'ai vue, c'est ${user.displayName}.`,
            importance: 1,
            valence: 0.9,
            tags: ['naissance', 'prenom'],
            occurredAt: new Date(now),
            pinned: true,
            dedupeKey: 'milestone:birth',
          },
          tx,
        );
        await this.memory.store(
          characterId,
          {
            type: 'semantic',
            kind: 'user_fact',
            content: `La personne qui prend soin de moi s'appelle ${user.displayName}.`,
            importance: 0.9,
            tags: ['prenom'],
            occurredAt: new Date(now),
            dedupeKey: 'user:name',
          },
          tx,
        );
      });
      const loaded = await this.store.load(characterId, this.presence.isPresent(characterId));
      return toCharacterView(loaded, now);
    });
  }

  /** Fait avancer la simulation jusqu'à maintenant et renvoie l'état chargé (à jour). */
  async sync(characterId: string): Promise<LoadedCharacter> {
    return this.serialize(characterId, () => this.syncUnlocked(characterId));
  }

  /**
   * Personnalisation : remplace les champs donnés de l'apparence (valeurs déjà validées contre le
   * catalogue). L'apparence n'est pas écrite par la simulation, une mise à jour simple suffit.
   */
  async updateAppearance(userId: string, patch: Partial<Appearance>): Promise<CharacterView> {
    const id = await this.requireIdForUser(userId);
    const character = await this.db.character.findUniqueOrThrow({ where: { id }, select: { appearance: true } });
    const next: Appearance = { ...(character.appearance as unknown as Appearance), ...patch };
    await this.db.character.update({ where: { id }, data: { appearance: asJson(next) } });
    const view = await this.view(userId);
    if (!view) throw new HttpError(404, 'no_character', "Tu n'as pas encore de compagnon.");
    return view;
  }

  async view(userId: string): Promise<CharacterView | null> {
    const id = await this.findIdForUser(userId);
    if (!id) return null;
    const loaded = await this.sync(id);
    await this.markSeen(id);
    return toCharacterView(loaded, this.clock.now());
  }

  /**
   * Applique une modification (cadeau, interaction…) sur un état à jour, puis sauvegarde.
   * En cas de conflit de version (autre processus), l'opération est rejouée sur un état relu.
   */
  async mutate<T>(characterId: string, fn: (loaded: LoadedCharacter, now: number) => Promise<Mutation<T>>): Promise<{ loaded: LoadedCharacter; result: T }> {
    return this.serialize(characterId, async () => {
      for (let attempt = 0; ; attempt++) {
        try {
          const loaded = await this.syncUnlocked(characterId);
          this.assertAlive(loaded);
          const now = this.clock.now();
          const mutation = await fn(loaded, now);
          await this.store.persist(loaded, mutation.state, mutation.events, mutation.extra);
          this.emit(characterId, loaded, mutation.events);
          await this.markSeen(characterId);
          return { loaded, result: mutation.result };
        } catch (error) {
          if (error instanceof VersionConflictError && attempt < 2) continue;
          throw error;
        }
      }
    });
  }

  private async syncUnlocked(characterId: string): Promise<LoadedCharacter> {
    for (let attempt = 0; ; attempt++) {
      const previous = this.presence.simulatedPresence(characterId);
      const present = this.presence.isPresent(characterId);
      const loaded = await this.store.load(characterId, previous);
      if (loaded.character.status !== 'alive') return loaded;
      const now = this.clock.now();
      const { state, events, changed } = this.simulate(characterId, loaded.state, now, previous, present);
      if (events.length === 0 && !changed) {
        loaded.state = state;
        return loaded;
      }
      try {
        const extra = await this.spontaneous?.consider(loaded, state, events, now, present);
        await this.store.persist(loaded, state, events, extra);
        this.presence.markSimulated(characterId, present);
        this.emit(characterId, loaded, events);
        return loaded;
      } catch (error) {
        if (error instanceof VersionConflictError && attempt < 2) continue;
        throw error;
      }
    }
  }

  /**
   * Avance la simulation jusqu'à `now`. Si la présence de l'utilisateur a changé depuis la dernière
   * simulation, l'intervalle est découpé : l'ancienne présence s'applique jusqu'au changement (arrivée
   * maintenant, ou départ à la fin de la fenêtre de présence), la nouvelle ensuite.
   */
  private simulate(
    characterId: string,
    input: SimState,
    now: number,
    previous: boolean,
    present: boolean,
  ): { state: SimState; events: SimEvent[]; changed: boolean } {
    if (previous === present) {
      const { state, events } = advance({ ...input, userPresent: present }, now);
      return { state, events, changed: false };
    }
    const leftAt = this.presence.leftAt(characterId) ?? now;
    const pivotAt = Math.max(input.lastSimulatedAt, input.anchorAt, Math.min(present ? now : leftAt, now));
    const first = advance({ ...input, userPresent: previous }, pivotAt);
    const pivot = { ...reanchor(first.state, pivotAt), userPresent: present };
    const second = advance(pivot, now);
    return { state: second.state, events: [...first.events, ...second.events], changed: true };
  }

  private assertAlive(loaded: LoadedCharacter): void {
    if (loaded.character.status !== 'alive') throw new HttpError(409, 'not_hatched', "Ton compagnon n'est pas encore né.");
  }

  private emit(characterId: string, loaded: LoadedCharacter, events: SimEvent[]): void {
    for (const listener of this.listeners) {
      try {
        listener(characterId, loaded, events);
      } catch {
        // Un abonné défaillant ne doit jamais casser la simulation.
      }
    }
  }

  /** File d'attente par personnage : une seule opération à la fois dans ce processus. */
  private serialize<T>(characterId: string, task: () => Promise<T>): Promise<T> {
    const previous = this.locks.get(characterId) ?? Promise.resolve();
    const run = previous.then(task, task);
    const settled = run.catch(() => undefined);
    this.locks.set(characterId, settled);
    void settled.then(() => {
      if (this.locks.get(characterId) === settled) this.locks.delete(characterId);
    });
    return run;
  }
}
