import type { EmbeddingProvider } from './AI/EmbeddingProvider.ts';
import type { GroqProvider } from './AI/GroqProvider.ts';
import type { AppConfig } from './config.ts';
import type { Db } from './db.ts';
import type { Clock } from './lib/clock.ts';
import type { AuthService } from './services/AuthService.ts';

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
  limits: Limits;
}
