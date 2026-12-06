import { createServer, type IncomingMessage, type Server, type ServerResponse } from 'node:http';
import type { AddressInfo } from 'node:net';

/**
 * Faux serveur compatible avec l'API GroqCloud (OpenAI v1), pour les tests automatisés
 * uniquement. Il ne produit AUCUNE vraie réponse d'IA : il permet de vérifier le streaming,
 * les réessais, les erreurs et la circulation du contexte sans dépendre du réseau.
 */

export interface MockRequestBody {
  model: string;
  messages: { role: string; content: string }[];
  stream?: boolean;
  response_format?: { type: string };
  max_completion_tokens?: number;
}

export type MockReply =
  | { kind: 'text'; text: string; delayMs?: number }
  | { kind: 'error'; status: number; headers?: Record<string, string>; body?: unknown }
  | { kind: 'hang' };

export type MockHandler = (body: MockRequestBody) => MockReply;

export class MockGroqServer {
  private server: Server | null = null;
  /** Réponses scriptées consommées dans l'ordre avant le gestionnaire par défaut. */
  readonly queue: MockReply[] = [];
  readonly requests: MockRequestBody[] = [];
  handler: MockHandler = defaultHandler;

  async start(port = 0): Promise<string> {
    this.server = createServer((req, res) => {
      void this.route(req, res);
    });
    await new Promise<void>((resolve) => this.server?.listen(port, '127.0.0.1', resolve));
    const address = this.server.address() as AddressInfo;
    return `http://127.0.0.1:${address.port}`;
  }

  async stop(): Promise<void> {
    const server = this.server;
    if (!server) return;
    server.closeAllConnections();
    await new Promise<void>((resolve) => server.close(() => resolve()));
    this.server = null;
  }

  reset(): void {
    this.queue.length = 0;
    this.requests.length = 0;
    this.handler = defaultHandler;
  }

  private async route(req: IncomingMessage, res: ServerResponse): Promise<void> {
    if (req.method === 'GET' && req.url === '/openai/v1/models') {
      return json(res, 200, {
        object: 'list',
        data: [
          { id: 'mock-chat', object: 'model' },
          { id: 'mock-fast', object: 'model' },
        ],
      });
    }
    if (req.method !== 'POST' || req.url !== '/openai/v1/chat/completions') return json(res, 404, { error: { message: 'not found' } });
    const raw = await readBody(req);
    const body = JSON.parse(raw) as MockRequestBody;
    this.requests.push(body);
    const reply = this.queue.shift() ?? this.handler(body);
    if (reply.kind === 'hang') return;
    if (reply.kind === 'error') {
      for (const [k, v] of Object.entries(reply.headers ?? {})) res.setHeader(k, v);
      return json(res, reply.status, reply.body ?? { error: { message: `mock error ${reply.status}`, type: 'mock' } });
    }
    if (reply.delayMs) await new Promise((r) => setTimeout(r, reply.delayMs));
    const promptTokens = Math.ceil(body.messages.reduce((s, m) => s + m.content.length, 0) / 4);
    const completionTokens = Math.ceil(reply.text.length / 4);
    if (!body.stream) {
      return json(res, 200, {
        id: 'mock-cmpl',
        object: 'chat.completion',
        created: Math.floor(Date.now() / 1000),
        model: body.model,
        choices: [{ index: 0, message: { role: 'assistant', content: reply.text }, finish_reason: 'stop' }],
        usage: { prompt_tokens: promptTokens, completion_tokens: completionTokens, total_tokens: promptTokens + completionTokens },
      });
    }
    res.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-cache', connection: 'keep-alive' });
    const pieces = reply.text.match(/.{1,6}/gsu) ?? [];
    for (const piece of pieces) {
      res.write(`data: ${JSON.stringify(chunk(body.model, { content: piece }, null))}\n\n`);
      await new Promise((r) => setTimeout(r, 5));
    }
    const final = {
      ...chunk(body.model, {}, 'stop'),
      x_groq: { id: 'mock', usage: { prompt_tokens: promptTokens, completion_tokens: completionTokens, total_tokens: promptTokens + completionTokens } },
    };
    res.write(`data: ${JSON.stringify(final)}\n\n`);
    res.write('data: [DONE]\n\n');
    res.end();
  }
}

function chunk(model: string, delta: { content?: string }, finish: string | null) {
  return {
    id: 'mock-chunk',
    object: 'chat.completion.chunk',
    created: Math.floor(Date.now() / 1000),
    model,
    choices: [{ index: 0, delta, finish_reason: finish }],
  };
}

/** Réponse par défaut : clairement marquée comme factice. */
function defaultHandler(body: MockRequestBody): MockReply {
  if (body.response_format?.type === 'json_object') return { kind: 'text', text: '{"user_facts":[],"moments":[],"opinions":[]}' };
  const last = [...body.messages].reverse().find((m) => m.role === 'user')?.content ?? '';
  return { kind: 'text', text: `<expr:happy> [réponse factice du serveur de test] Tu as dit : « ${last.slice(0, 80)} »` };
}

function json(res: ServerResponse, status: number, payload: unknown): void {
  res.writeHead(status, { 'content-type': 'application/json' });
  res.end(JSON.stringify(payload));
}

function readBody(req: IncomingMessage): Promise<string> {
  return new Promise((resolve, reject) => {
    let data = '';
    req.setEncoding('utf8');
    req.on('data', (c: string) => {
      data += c;
    });
    req.on('end', () => resolve(data));
    req.on('error', reject);
  });
}

// Exécution directe (`npm run mock-groq`) : utile pour les tests de bout en bout.
if (import.meta.url === `file://${process.argv[1]}`) {
  const mock = new MockGroqServer();
  const port = Number(process.env.MOCK_GROQ_PORT ?? 8799);
  void mock.start(port).then((url) => {
    process.stdout.write(`Faux serveur Groq (tests uniquement) sur ${url}\n`);
  });
}
