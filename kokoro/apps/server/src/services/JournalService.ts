import { ACTIVITIES, type ActivityKind, type ArtworkView, getItem, type InterestTag, type JournalEntryView, ROOM_IN, type RoomId } from '@kokoro/shared';
import type { Db } from '../db.ts';
import { type Pronoun, resolveInclusive } from '../lib/grammar.ts';
import { INTEREST_WORDS } from '../simulation/spontaneous.ts';
import { toArtworkView } from './views.ts';

const MAX_LIMIT = 100;
/** En dessous, l'activité est de la routine (manger, dormir…) et n'a pas sa place dans le journal. */
const NOTABLE_MEMORABILITY = 0.1;

/** « j'ai lu » → « a lu », « je me suis prélassé·e » → « s'est prélassé·e ». */
export function thirdPersonPast(pastLabel: string): string {
  return pastLabel
    .replace(/^j'ai /, 'a ')
    .replace(/^je me suis /, "s'est ")
    .replace(/^je suis /, 'est ');
}

/**
 * Journal de vie : narration courte, à la troisième personne, construite uniquement à partir de
 * ce que la simulation a enregistré (activités notables terminées, créations, passions, cadeaux,
 * objets épuisés). Rien n'est inventé ni demandé à l'IA. Quand une activité a laissé un souvenir,
 * la phrase du personnage est citée.
 */
export class JournalService {
  constructor(private readonly db: Db) {}

  async journal(characterId: string, options: { before?: Date; limit?: number } = {}): Promise<JournalEntryView[]> {
    const limit = Math.min(MAX_LIMIT, options.limit ?? 30);
    const lt = options.before ? { lt: options.before } : undefined;
    const character = await this.db.character.findUniqueOrThrow({ where: { id: characterId }, select: { name: true, identity: true } });
    const name = character.name ?? 'Ton compagnon';
    const pronoun = (character.identity as { pronoun?: Pronoun } | null)?.pronoun ?? 'iel';
    // Le dessin a sa propre entrée (l'œuvre) ; les activités de routine sont écartées.
    const notable = (Object.keys(ACTIVITIES) as ActivityKind[]).filter((k) => k !== 'draw' && ACTIVITIES[k].memorability >= NOTABLE_MEMORABILITY);

    const [activities, artworks, events] = await Promise.all([
      this.db.activity.findMany({
        where: { characterId, status: 'done', kind: { in: notable }, endedAt: lt ?? { not: null } },
        orderBy: { endedAt: 'desc' },
        take: limit + 1,
      }),
      this.db.artwork.findMany({ where: { characterId, createdAt: lt }, orderBy: { createdAt: 'desc' }, take: limit + 1 }),
      this.db.event.findMany({
        where: { characterId, type: { in: ['birth', 'passion_discovered', 'gift', 'object_depleted'] }, occurredAt: lt },
        orderBy: { occurredAt: 'desc' },
        take: limit + 1,
      }),
    ]);
    // Souvenirs laissés par ces activités : même instant que la fin de l'activité.
    const ends = activities.flatMap((a) => (a.endedAt ? [a.endedAt] : []));
    const memories =
      ends.length > 0
        ? await this.db.memory.findMany({ where: { characterId, type: 'episodic', kind: 'activity', archived: false, occurredAt: { in: ends } } })
        : [];
    const quotes = new Map(memories.map((m) => [`${m.tags[0]}|${m.occurredAt.getTime()}`, m.content]));

    const entries: JournalEntryView[] = [];
    for (const a of activities) {
      const def = ACTIVITIES[a.kind as ActivityKind];
      if (!def || !a.endedAt) continue;
      const where = ROOM_IN[a.roomId as RoomId];
      const sentence = `${name} ${thirdPersonPast(def.pastLabel)}${where ? ` ${where}` : ''}`;
      const quote = quotes.get(`${a.kind}|${a.endedAt.getTime()}`);
      entries.push({
        id: `act:${a.id}`,
        at: a.endedAt.toISOString(),
        kind: quote ? 'discovery' : 'activity',
        text: quote ? `${sentence} : « ${quote} »` : `${sentence}.`,
        artworkId: null,
      });
    }
    for (const art of artworks) {
      entries.push({
        id: `art:${art.id}`,
        at: art.createdAt.toISOString(),
        kind: 'artwork',
        text: `${name} a terminé un dessin : « ${art.title} ».`,
        artworkId: art.id,
      });
    }
    for (const e of events) {
      const payload = (e.payload ?? {}) as { interest?: InterestTag; itemId?: string };
      const base = { id: `evt:${e.id}`, at: e.occurredAt.toISOString(), artworkId: null };
      if (e.type === 'birth') entries.push({ ...base, kind: 'visit', text: `${name} est arrivé·e dans la maison.` });
      else if (e.type === 'passion_discovered' && payload.interest)
        entries.push({ ...base, kind: 'passion', text: `${name} s'est découvert une passion : ${INTEREST_WORDS[payload.interest]}.` });
      else if (e.type === 'gift' && payload.itemId) entries.push({ ...base, kind: 'gift', text: `${name} a reçu un cadeau : ${itemName(payload.itemId)}.` });
      else if (e.type === 'object_depleted' && payload.itemId)
        entries.push({ ...base, kind: 'depleted', text: `${name} a terminé : ${itemName(payload.itemId)}.` });
    }
    // Accords (« arrivé·e », « prélassé·e ») selon le pronom, comme dans le reste de l'interface.
    for (const entry of entries) entry.text = resolveInclusive(entry.text, pronoun);
    entries.sort((a, b) => (a.at < b.at ? 1 : a.at > b.at ? -1 : a.id.localeCompare(b.id)));
    return withoutSplitInstant(entries, limit);
  }

  async artworks(characterId: string, options: { before?: Date; limit?: number } = {}): Promise<ArtworkView[]> {
    const rows = await this.db.artwork.findMany({
      where: { characterId, createdAt: options.before ? { lt: options.before } : undefined },
      orderBy: { createdAt: 'desc' },
      take: Math.min(MAX_LIMIT, options.limit ?? 24),
    });
    return rows.map(toArtworkView);
  }
}

/**
 * La page suivante commence strictement avant la dernière date de celle-ci. Plusieurs faits peuvent
 * partager un même instant (fin d'un repas et objet épuisé) : si la coupure tombe au milieu d'un
 * instant, il est laissé entier à la page suivante plutôt que coupé en deux, ce qui en perdrait une
 * partie. Seule exception : une page faite d'un seul instant, renvoyée telle quelle.
 */
function withoutSplitInstant(sorted: JournalEntryView[], limit: number): JournalEntryView[] {
  const page = sorted.slice(0, limit);
  const last = page.at(-1);
  // Chaque source est lue avec une ligne de plus que la page : si un instant est coupé (entre deux
  // sources ou dans une même source), l'entrée qui suit la page tombe forcément au même instant.
  if (!last || sorted[limit]?.at !== last.at) return page;
  const earlier = page.filter((e) => e.at !== last.at);
  return earlier.length > 0 ? earlier : page;
}

function itemName(itemId: string): string {
  try {
    return getItem(itemId).name;
  } catch {
    return 'un objet';
  }
}
