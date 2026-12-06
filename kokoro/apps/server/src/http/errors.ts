import type { FastifyError, FastifyReply, FastifyRequest } from 'fastify';
import type { z } from 'zod';
import { AiUnavailableError } from '../AI/GroqProvider.ts';
import { AuthError } from '../services/AuthService.ts';

/** Erreur métier destinée au client : le message est affiché tel quel, il ne doit rien révéler d'interne. */
export class HttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
    this.name = 'HttpError';
  }
}

export function parse<T extends z.ZodType>(schema: T, value: unknown): z.infer<T> {
  const result = schema.safeParse(value);
  if (!result.success) {
    const first = result.error.issues[0];
    throw new HttpError(400, 'invalid_input', first ? `${first.path.join('.') || 'requête'} : ${first.message}` : 'Requête invalide');
  }
  return result.data;
}

export function errorHandler(error: FastifyError | Error, request: FastifyRequest, reply: FastifyReply): void {
  if (error instanceof HttpError) {
    void reply.status(error.status).send({ error: error.code, message: error.message });
    return;
  }
  if (error instanceof AuthError) {
    void reply.status(error.code === 'email_taken' ? 409 : 401).send({ error: error.code, message: error.message });
    return;
  }
  if (error instanceof AiUnavailableError) {
    void reply.status(503).send({ error: `ai_${error.reason}`, message: error.message });
    return;
  }
  const status = (error as FastifyError).statusCode;
  if (status && status >= 400 && status < 500) {
    // Erreurs de Fastify lui-même (JSON mal formé, limite de débit…) : messages sans détail interne.
    void reply.status(status).send({
      error: (error as FastifyError).code ?? 'bad_request',
      message: status === 429 ? 'Trop de requêtes, réessaie dans un instant.' : 'Requête invalide',
    });
    return;
  }
  request.log.error({ err: error }, 'Erreur interne');
  void reply.status(500).send({ error: 'internal', message: 'Une erreur interne est survenue.' });
}
