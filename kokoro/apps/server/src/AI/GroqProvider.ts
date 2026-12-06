import Groq, { APIConnectionError, APIConnectionTimeoutError, APIError, APIUserAbortError } from 'groq-sdk';
import type { AiConfig } from '../config.ts';

/**
 * Unique point de contact avec GroqCloud. Aucun autre module n'importe le SDK Groq :
 * gestion des modèles (configurés par l'environnement), timeouts, réessais avec backoff,
 * respect de `retry-after`, disjoncteur, limitation par utilisateur, budget de tokens,
 * streaming et journal de consommation.
 */

export type ModelRole = 'chat' | 'fast';

export interface ChatMessage {
  role: 'system' | 'user' | 'assistant';
  content: string;
}

export interface CompletionRequest {
  userId: string;
  purpose: string;
  model: ModelRole;
  messages: ChatMessage[];
  maxTokens: number;
  temperature?: number;
  /** Demande une réponse JSON (mode JSON de l'API). */
  json?: boolean;
  signal?: AbortSignal;
}

export interface CompletionResult {
  text: string;
  model: string;
  promptTokens: number;
  completionTokens: number;
  latencyMs: number;
}

export type AiFailureReason = 'not_configured' | 'circuit_open' | 'rate_limited' | 'budget_exceeded' | 'auth' | 'timeout' | 'upstream' | 'aborted';

export class AiUnavailableError extends Error {
  constructor(
    readonly reason: AiFailureReason,
    message: string,
  ) {
    super(message);
    this.name = 'AiUnavailableError';
  }
}

export interface UsageEntry {
  userId: string;
  purpose: string;
  model: string;
  promptTokens: number;
  completionTokens: number;
  latencyMs: number;
  ok: boolean;
}

export interface UsageRecorder {
  record(entry: UsageEntry): Promise<void>;
  tokensToday(userId: string): Promise<number>;
}

export interface ProviderLogger {
  warn(obj: object, msg: string): void;
  info(obj: object, msg: string): void;
}

/** Sous-ensemble du client Groq utilisé : permet l'injection d'un double en test. */
export type GroqClient = Pick<Groq, 'chat' | 'models'>;

const CIRCUIT_THRESHOLD = 5;
const CIRCUIT_COOLDOWN_MS = 60_000;
const MAX_RETRY_AFTER_MS = 10_000;

export class GroqProvider {
  private readonly client: GroqClient | null;
  private consecutiveFailures = 0;
  private circuitOpenUntil = 0;
  private lastAuthFailure = false;
  private readonly windows = new Map<string, number[]>();

  constructor(
    private readonly cfg: AiConfig,
    private readonly usage: UsageRecorder,
    private readonly logger: ProviderLogger,
    client?: GroqClient,
    private readonly sleep: (ms: number) => Promise<void> = (ms) => new Promise((r) => setTimeout(r, ms)),
  ) {
    this.client = client ?? (cfg.apiKey ? new Groq({ apiKey: cfg.apiKey, baseURL: cfg.baseUrl, timeout: cfg.timeoutMs, maxRetries: 0 }) : null);
  }

  get configured(): boolean {
    return this.client !== null && Boolean(this.cfg.chatModel && this.cfg.fastModel);
  }

  status(): { configured: boolean; degraded: boolean } {
    return { configured: this.configured, degraded: this.lastAuthFailure || Date.now() < this.circuitOpenUntil };
  }

  modelFor(role: ModelRole): string {
    const model = role === 'chat' ? this.cfg.chatModel : this.cfg.fastModel;
    if (!model) throw new AiUnavailableError('not_configured', `Modèle « ${role} » non configuré`);
    return model;
  }

  /** Vérifie au démarrage que les modèles configurés existent chez Groq (journalise seulement). */
  async verifyModels(): Promise<void> {
    if (!this.client || !this.configured) return;
    try {
      const list = await this.client.models.list();
      const ids = new Set(list.data.map((m) => m.id));
      for (const role of ['chat', 'fast'] as const) {
        const model = this.modelFor(role);
        if (!ids.has(model)) this.logger.warn({ model, role }, 'Modèle Groq configuré introuvable dans le catalogue du compte');
      }
    } catch (error) {
      this.logger.warn({ reason: describe(error) }, 'Impossible de vérifier les modèles Groq au démarrage');
    }
  }

  async complete(req: CompletionRequest): Promise<CompletionResult> {
    return this.run(req, async (client, model) => {
      const res = await client.chat.completions.create(
        {
          model,
          messages: req.messages,
          max_completion_tokens: req.maxTokens,
          temperature: req.temperature ?? 0.8,
          ...(req.json ? { response_format: { type: 'json_object' as const } } : {}),
        },
        { signal: req.signal },
      );
      const text = res.choices[0]?.message?.content ?? '';
      return { text, promptTokens: res.usage?.prompt_tokens ?? 0, completionTokens: res.usage?.completion_tokens ?? 0 };
    });
  }

  /**
   * Réponse en streaming. Les réessais ne sont tentés que si aucune donnée n'a encore été émise,
   * pour ne jamais dupliquer du texte déjà affiché.
   */
  async stream(req: CompletionRequest, onDelta: (delta: string) => void): Promise<CompletionResult> {
    return this.run(req, async (client, model, markEmitted) => {
      const stream = await client.chat.completions.create(
        { model, messages: req.messages, max_completion_tokens: req.maxTokens, temperature: req.temperature ?? 0.85, stream: true },
        { signal: req.signal },
      );
      let text = '';
      let promptTokens = 0;
      let completionTokens = 0;
      for await (const chunk of stream) {
        const delta = chunk.choices[0]?.delta?.content ?? '';
        if (delta) {
          markEmitted();
          text += delta;
          onDelta(delta);
        }
        const usage = chunk.x_groq?.usage;
        if (usage) {
          promptTokens = usage.prompt_tokens ?? promptTokens;
          completionTokens = usage.completion_tokens ?? completionTokens;
        }
      }
      return { text, promptTokens, completionTokens };
    });
  }

  private async run(
    req: CompletionRequest,
    call: (client: GroqClient, model: string, markEmitted: () => void) => Promise<{ text: string; promptTokens: number; completionTokens: number }>,
  ): Promise<CompletionResult> {
    if (!this.client || !this.configured) throw new AiUnavailableError('not_configured', 'IA non configurée (GROQ_API_KEY absente)');
    if (Date.now() < this.circuitOpenUntil) throw new AiUnavailableError('circuit_open', 'IA momentanément indisponible');
    this.takeRateSlot(req.userId);
    if (this.cfg.dailyTokenBudget > 0 && (await this.usage.tokensToday(req.userId)) >= this.cfg.dailyTokenBudget) {
      throw new AiUnavailableError('budget_exceeded', 'Budget quotidien de tokens atteint');
    }

    const model = this.modelFor(req.model);
    let attempt = 0;
    for (;;) {
      const started = Date.now();
      let emitted = false;
      try {
        const out = await call(this.client, model, () => {
          emitted = true;
        });
        this.consecutiveFailures = 0;
        this.lastAuthFailure = false;
        const result = { ...out, model, latencyMs: Date.now() - started };
        await this.safeRecord({
          userId: req.userId,
          purpose: req.purpose,
          model,
          promptTokens: out.promptTokens,
          completionTokens: out.completionTokens,
          latencyMs: result.latencyMs,
          ok: true,
        });
        return result;
      } catch (error) {
        const decision = this.classify(error, attempt, emitted);
        await this.safeRecord({
          userId: req.userId,
          purpose: req.purpose,
          model,
          promptTokens: 0,
          completionTokens: 0,
          latencyMs: Date.now() - started,
          ok: false,
        });
        if (decision.retryInMs === null) {
          if (decision.countsAsFailure) this.registerFailure();
          this.logger.warn({ purpose: req.purpose, reason: decision.reason, attempt, detail: describe(error) }, 'Appel Groq en échec');
          throw new AiUnavailableError(decision.reason, decision.message);
        }
        attempt++;
        this.logger.info({ purpose: req.purpose, attempt, waitMs: decision.retryInMs, detail: describe(error) }, 'Nouvel essai Groq');
        await this.sleep(decision.retryInMs);
      }
    }
  }

  private classify(
    error: unknown,
    attempt: number,
    emitted: boolean,
  ): { reason: AiFailureReason; message: string; retryInMs: number | null; countsAsFailure: boolean } {
    const canRetry = attempt < this.cfg.maxRetries && !emitted;
    const backoff = Math.min(8_000, 400 * 2 ** attempt) + Math.floor(Math.random() * 250);
    if (error instanceof APIUserAbortError) return { reason: 'aborted', message: 'Requête annulée', retryInMs: null, countsAsFailure: false };
    if (error instanceof APIConnectionError) {
      const timeout = error instanceof APIConnectionTimeoutError;
      return {
        reason: timeout ? 'timeout' : 'upstream',
        message: timeout ? 'Délai dépassé' : 'Groq injoignable',
        retryInMs: canRetry ? backoff : null,
        countsAsFailure: true,
      };
    }
    if (error instanceof APIError) {
      const status = error.status ?? 0;
      if (status === 429) {
        const retryAfter = parseRetryAfter(error.headers?.get('retry-after') ?? null);
        const wait = retryAfter ?? backoff;
        const retry = canRetry && wait <= MAX_RETRY_AFTER_MS;
        return { reason: 'rate_limited', message: 'Limite de requêtes Groq atteinte', retryInMs: retry ? wait : null, countsAsFailure: false };
      }
      if (status === 401 || status === 403) {
        this.lastAuthFailure = true;
        return { reason: 'auth', message: 'Clé Groq refusée', retryInMs: null, countsAsFailure: true };
      }
      if (status >= 500) return { reason: 'upstream', message: 'Erreur du service Groq', retryInMs: canRetry ? backoff : null, countsAsFailure: true };
      return { reason: 'upstream', message: `Requête refusée par Groq (${status})`, retryInMs: null, countsAsFailure: false };
    }
    return { reason: 'upstream', message: 'Erreur inattendue du fournisseur IA', retryInMs: null, countsAsFailure: true };
  }

  private registerFailure(): void {
    this.consecutiveFailures++;
    if (this.consecutiveFailures >= CIRCUIT_THRESHOLD) {
      this.circuitOpenUntil = Date.now() + CIRCUIT_COOLDOWN_MS;
      this.consecutiveFailures = 0;
      this.logger.warn({ cooldownMs: CIRCUIT_COOLDOWN_MS }, 'Disjoncteur IA ouvert');
    }
  }

  private takeRateSlot(userId: string): void {
    const now = Date.now();
    const window = (this.windows.get(userId) ?? []).filter((t) => now - t < 60_000);
    if (window.length >= this.cfg.requestsPerMinute) {
      this.windows.set(userId, window);
      throw new AiUnavailableError('rate_limited', 'Trop de requêtes IA en une minute');
    }
    window.push(now);
    this.windows.set(userId, window);
  }

  private async safeRecord(entry: UsageEntry): Promise<void> {
    try {
      await this.usage.record(entry);
    } catch (error) {
      this.logger.warn({ detail: describe(error) }, "Échec d'enregistrement de la consommation IA");
    }
  }
}

function parseRetryAfter(value: string | null): number | null {
  if (!value) return null;
  const seconds = Number(value);
  if (Number.isFinite(seconds)) return Math.max(0, Math.round(seconds * 1000));
  const date = Date.parse(value);
  return Number.isFinite(date) ? Math.max(0, date - Date.now()) : null;
}

/** Description d'erreur sans données sensibles (jamais la clé ni le contenu des messages). */
function describe(error: unknown): string {
  if (error instanceof APIError) return `${error.constructor.name}(${error.status ?? 'n/a'})`;
  if (error instanceof Error) return error.name;
  return 'unknown';
}
