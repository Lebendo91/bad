import { afterEach, describe, expect, it, vi } from 'vitest';
import { streamChat } from './chat.ts';
import { SseParser } from './sse.ts';

describe('SseParser', () => {
  it('reconstitue des messages coupés n’importe où, y compris entre \\r et \\n', () => {
    const parser = new SseParser();
    const raw = 'event: delta\r\ndata: {"text":"Coucou"}\r\n\r\nevent: done\r\ndata: {"ok":true}\r\n\r\n';
    const messages = [];
    for (let i = 0; i < raw.length; i += 3) messages.push(...parser.push(raw.slice(i, i + 3)));
    expect(messages).toEqual([
      { event: 'delta', data: '{"text":"Coucou"}' },
      { event: 'done', data: '{"ok":true}' },
    ]);
  });

  it('ignore les commentaires et joint les lignes data multiples', () => {
    const parser = new SseParser();
    expect(parser.push(': ping\n\ndata: a\ndata: b\n\n')).toEqual([{ event: 'message', data: 'a\nb' }]);
  });
});

function sseResponse(chunks: string[], status = 200): Response {
  const encoder = new TextEncoder();
  const body = new ReadableStream<Uint8Array>({
    start(controller) {
      for (const chunk of chunks) controller.enqueue(encoder.encode(chunk));
      controller.close();
    },
  });
  return new Response(body, { status, headers: { 'content-type': 'text/event-stream' } });
}

describe('streamChat', () => {
  afterEach(() => vi.unstubAllGlobals());

  it('transmet les morceaux puis renvoie l’échange complet', async () => {
    const turn = { userMessage: { id: 'u' }, reply: { id: 'r', content: 'Salut !' }, character: {}, aiFailure: null };
    const fetchMock = vi.fn(async () =>
      sseResponse(['event: delta\ndata: {"text":"Sa"}\n\nevent: del', 'ta\ndata: {"text":"lut !"}\n\n', `event: done\ndata: ${JSON.stringify(turn)}\n\n`]),
    );
    vi.stubGlobal('fetch', fetchMock);
    const deltas: string[] = [];
    const result = await streamChat('Coucou', (t) => deltas.push(t));
    expect(deltas).toEqual(['Sa', 'lut !']);
    expect(result).toEqual(turn);
    const [url, init] = fetchMock.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe('/api/chat');
    expect(JSON.parse(String(init.body))).toEqual({ text: 'Coucou' });
  });

  it('remonte un événement error comme une erreur lisible', async () => {
    vi.stubGlobal('fetch', async () => sseResponse(['event: error\ndata: {"code":"internal","message":"Une erreur est survenue."}\n\n']));
    await expect(streamChat('x', () => undefined)).rejects.toMatchObject({ code: 'internal', message: 'Une erreur est survenue.' });
  });

  it('signale un flux coupé avant la fin', async () => {
    vi.stubGlobal('fetch', async () => sseResponse(['event: delta\ndata: {"text":"Sa"}\n\n']));
    await expect(streamChat('x', () => undefined)).rejects.toMatchObject({ code: 'stream_interrupted' });
  });

  it('remonte le message du serveur quand la requête est refusée', async () => {
    vi.stubGlobal('fetch', async () => new Response(JSON.stringify({ error: 'rate_limited', message: 'Doucement !' }), { status: 429 }));
    await expect(streamChat('x', () => undefined)).rejects.toMatchObject({ status: 429, code: 'rate_limited', message: 'Doucement !' });
  });
});
