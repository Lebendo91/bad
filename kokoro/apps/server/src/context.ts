import type { EmbeddingProvider } from './AI/EmbeddingProvider.ts';
import type { GroqProvider } from './AI/GroqProvider.ts';
import { MemoryEngine } from './AI/MemoryEngine.ts';
import type { AppConfig } from './config.ts';
import type { Db } from './db.ts';
import type { Clock } from './lib/clock.ts';
import { AuthService } from './services/AuthService.ts';
import { CharacterService } from './services/CharacterService.ts';
import { CharacterStore } from './services/CharacterStore.ts';
import { InteractionService } from './services/InteractionService.ts';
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
  limits: Limits;
}

export function createContext(input: { config: AppConfig; db: Db; clock: Clock; ai: GroqProvider; embeddings: EmbeddingProvider; limits: Limits }): AppContext {
  const memory = new MemoryEngine(input.db, input.embeddings);
  const store = new CharacterStore(input.db, memory);
  const characters = new CharacterService(input.db, input.clock, store, memory);
  return {
    ...input,
    auth: new AuthService(input.db),
    memory,
    characters,
    world: new WorldService(input.db, characters),
    interactions: new InteractionService(input.db, characters, memory),
  };
}
