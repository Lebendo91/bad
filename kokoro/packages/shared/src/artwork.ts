/**
 * Créations du personnage. Un dessin est entièrement déterminé par (sujet, graine) : le serveur
 * choisit et enregistre ces deux valeurs, le client dessine l'image avec `drawArtwork` (même
 * résultat partout : sur la toile du chevalet, sur la corde à dessins, dans la galerie).
 */

export const ARTWORK_SUBJECTS = [
  'cat_swing',
  'cloud_bunny',
  'star_rain_garden',
  'teacup_house',
  'moon_crepe',
  'sleepy_dragon',
  'flying_whale',
  'constellation',
  'flower_vase',
  'self_portrait',
  'rainbow_hill',
  'strawberry_cake',
] as const;
export type ArtworkSubject = (typeof ARTWORK_SUBJECTS)[number];

/** Titre affiché, et complément pour une phrase à la première personne (« J'ai dessiné … »). */
export const ARTWORK_INFO: Record<ArtworkSubject, { title: string; phrase: string }> = {
  cat_swing: { title: 'Le chat sur la balançoire', phrase: 'un chat qui fait de la balançoire' },
  cloud_bunny: { title: 'Le nuage-lapin', phrase: 'un nuage en forme de lapin' },
  star_rain_garden: { title: "Pluie d'étoiles sur le jardin", phrase: "le jardin sous une pluie d'étoiles" },
  teacup_house: { title: 'La maison dans la tasse', phrase: 'une maison dans une tasse de thé' },
  moon_crepe: { title: 'La lune gourmande', phrase: 'la lune qui mange une crêpe' },
  sleepy_dragon: { title: 'Le dragon qui fait la sieste', phrase: 'un dragon tout doux qui fait la sieste' },
  flying_whale: { title: 'La baleine volante', phrase: 'une baleine qui vole au-dessus des toits' },
  constellation: { title: 'Ma constellation', phrase: 'une constellation inventée' },
  flower_vase: { title: "Les fleurs de l'atelier", phrase: "le bouquet de fleurs de l'atelier" },
  self_portrait: { title: 'Autoportrait', phrase: 'mon autoportrait' },
  rainbow_hill: { title: "L'arc-en-ciel sur la colline", phrase: 'un arc-en-ciel au-dessus d’une colline' },
  strawberry_cake: { title: 'Le gâteau rêvé', phrase: 'un gâteau aux fraises géant' },
};

/** Mélange déterministe de deux entiers (32 bits). */
export function mixSeed(a: number, b: number): number {
  let h = (a ^ Math.imul(b, 0x9e3779b1)) >>> 0;
  h = Math.imul(h ^ (h >>> 16), 0x85ebca6b) >>> 0;
  h = Math.imul(h ^ (h >>> 13), 0xc2b2ae35) >>> 0;
  return (h ^ (h >>> 16)) >>> 0;
}

/**
 * Sujet et graine du dessin d'une activité « dessiner » : fonction pure de la graine du personnage
 * et du début de l'activité. Le même dessin est donc affiché pendant qu'il se fait et enregistré à
 * la fin, sans rien stocker de plus pendant l'activité.
 */
export function creationFor(characterSeed: number, startedAt: number): { subject: ArtworkSubject; seed: number; title: string } {
  // 31 bits : la graine est stockée dans une colonne INTEGER (entier signé 32 bits).
  const seed = mixSeed(characterSeed, Math.floor(startedAt / 1000)) & 0x7fffffff;
  const subject = ARTWORK_SUBJECTS[seed % ARTWORK_SUBJECTS.length] as ArtworkSubject;
  return { subject, seed, title: ARTWORK_INFO[subject].title };
}

/**
 * Description vectorielle d'un dessin, dans un cadre de ARTWORK_WIDTH × ARTWORK_HEIGHT.
 * Les formes sont dans l'ordre où le personnage les trace : afficher les `n` premières montre
 * le dessin en cours (n proportionnel à l'avancement).
 */
export const ARTWORK_WIDTH = 160;
export const ARTWORK_HEIGHT = 120;

export interface ArtworkShape {
  /** Chemin SVG (commandes M, L, C, Q, Z), en coordonnées du cadre. */
  d: string;
  fill: string | null;
  stroke: string | null;
  strokeWidth: number;
  opacity?: number;
}

export interface ArtworkDrawing {
  background: string;
  shapes: ArtworkShape[];
}
