import { ContextBuilder } from './AI/ContextBuilder.ts';
import { ConversationEngine } from './AI/ConversationEngine.ts';
import type { EmbeddingProvider } from './AI/EmbeddingProvider.ts';
import type { GroqProvider, ProviderLogger } from './AI/GroqProvider.ts';
import { MemoryEngine } from './AI/MemoryEngine.ts';
import type { AppConfig } from './config.ts';
import type { Db } from './db.ts';
import type { Clock } from './lib/clock.ts';
import { AuthService } from './services/AuthService.ts';
import { CharacterService } from './services/CharacterService.ts';
import { CharacterStore } from './services/CharacterStore.ts';
import { InteractionService } from './services/InteractionService.ts';
import { JournalService } from './services/JournalService.ts';
import { PresenceTracker } from './services/PresenceTracker.ts';
import { SpontaneousService } from './services/SpontaneousService.ts';
import { VisitService } from './services/VisitService.ts';
import { WorldService } from './services/WorldService.ts';

export interface Limits {
  /** Requêtes par minute et par IP, toutes routes confondues. */
  globalPerMinute: number;
  /** Tentatives d'inscription / connexion par minute et par IP. */
  authPerMinute: number;
}

/** Dépendances partagées par les routes : construites une fois au démarrage, injectables en test. */
export interface AppContext {
  config: AppConfig;
  db: Db;
  clock: Clock;
  ai: GroqProvider;
  embeddings: EmbeddingProvider;
  auth: AuthService;
  memory: MemoryEngine;
  characters: CharacterService;
  world: WorldService;
  interactions: InteractionService;
  journal: JournalService;
  conversation: ConversationEngine;
  presence: PresenceTracker;
  visits: VisitService;
  limits: Limits;
}

export function createContext(input: {
  config: AppConfig;
  db: Db;
  clock: Clock;
  ai: GroqProvider;
  embeddings: EmbeddingProvider;
  limits: Limits;
  logger: ProviderLogger;
}): AppContext {
  const memory = new MemoryEngine(input.db, input.embeddings);
  const store = new CharacterStore(input.db, memory);
  const presence = new PresenceTracker(input.clock);
  const characters = new CharacterService(input.db, input.clock, store, memory, presence, new SpontaneousService(input.db));
  const { logger, ...rest } = input;
  const conversation = new ConversationEngine(input.db, input.ai, new ContextBuilder(input.db, memory), memory, characters, input.clock, logger);
  return {
    ...rest,
    auth: new AuthService(input.db),
    memory,
    characters,
    world: new WorldService(input.db, characters),
    interactions: new InteractionService(input.db, characters, memory),
    journal: new JournalService(input.db),
    conversation,
    presence,
    visits: new VisitService(input.db, input.clock, characters, conversation, memory, logger),
  };
}
