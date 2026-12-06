# KOKORO

Un petit compagnon virtuel qui vit dans sa maison même quand on n'est pas là : il dort, mange,
lit, jardine et dessine dans son atelier, se souvient de vous et vous parle. Sa vie est simulée
localement par le serveur ; l'IA (Groq) ne sert qu'à la conversation et à quelques réactions.

## Structure

| Dossier                  | Contenu                                                                                   |
| ------------------------ | ----------------------------------------------------------------------------------------- |
| `packages/shared`        | Types, catalogues (pièces, objets, activités), dessin des œuvres, partagés client/serveur |
| `apps/server`            | API Fastify 5, simulation, moteurs IA, Prisma 7 + PostgreSQL/pgvector                     |
| `apps/web`               | React 19, Vite, Tailwind 4, scène PixiJS 8, tests Playwright                              |
| `docs/adr`               | Décisions d'architecture                                                                  |
| `docs/redesign-audit.md` | Audit avant la refonte « atelier » et bilan après                                         |

## Prérequis

- Node.js 22 ou plus récent.
- PostgreSQL 16 avec l'extension `pgvector` (créée par la première migration).
- Facultatif : une clé GroqCloud. Sans clé, la vie simulée fonctionne et le personnage répond
  par des phrases préparées ; l'interface le signale.

## Installation

```bash
npm install
```

```bash
cp .env.example .env
```

Renseigner au minimum `DATABASE_URL` et `COOKIE_SECRET` dans `.env`. La clé `GROQ_API_KEY`
reste côté serveur : le client web ne la voit jamais.

```bash
npm run db:migrate
```

## Lancer en développement

Dans deux terminaux :

```bash
npm run dev:server
```

```bash
npm run dev:web
```

L'API écoute sur le port 8787, l'interface sur http://localhost:5173.

## Vérifier

```bash
npm run typecheck
```

```bash
npm run lint
```

```bash
npm test
```

Les tests serveur utilisent une base dédiée, `kokoro_test` par défaut (variable
`TEST_DATABASE_URL`) ; ils refusent toute base dont le nom ne finit pas par `_test`. Pour la
préparer une première fois :

```bash
DATABASE_URL=postgresql://kokoro:kokoro_dev@localhost:5432/kokoro_test npm run db:migrate
```

Les appels à Groq sont testés contre un faux serveur local : aucun test n'appelle le vrai service.

### Tests de bout en bout (Playwright)

Ils pilotent l'application réelle : lancer d'abord les deux serveurs de développement, puis :

```bash
npm run test:e2e
```

- Ils créent des comptes de test dans la base de développement (celle de `DATABASE_URL`).
- Le parcours des fonctions existantes (conversation, câlin, cadeau…) attend le mode sans IA et
  se met de côté si une clé Groq est configurée.
- `E2E_BASE_URL` permet de viser une autre adresse que http://localhost:5173.

## Documentation

- [ADR 0001 — Créations déterministes](docs/adr/0001-creations-deterministes.md)
- [ADR 0002 — Intentions de l'IA](docs/adr/0002-intentions-ia.md)
- [ADR 0003 — Aspect dessiné à la main](docs/adr/0003-aspect-dessine-a-la-main.md)
- [ADR 0004 — Évolution sans perte de données](docs/adr/0004-evolution-sans-perte-de-donnees.md)
- [CHANGELOG](CHANGELOG.md)
