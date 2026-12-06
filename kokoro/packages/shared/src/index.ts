export * from './artwork.ts';
export * from './artworkDrawing.ts';
export * from './catalog/activities.ts';
export * from './catalog/appearance.ts';
export * from './catalog/items.ts';
export * from './catalog/rooms.ts';
export * from './motion.ts';
export * from './types.ts';

/** Titres de relation, indexés par niveau (0..5). */
export const RELATIONSHIP_TITLES = [
  'Inconnu·e curieux·se',
  'Nouvelle connaissance',
  'Copain·ine',
  'Ami·e proche',
  'Meilleur·e ami·e',
  'Âme sœur de cœur',
] as const;

export const relationshipLevel = (affection: number, familiarity: number): number => {
  const score = affection * 0.6 + familiarity * 0.4;
  if (score >= 85) return 5;
  if (score >= 65) return 4;
  if (score >= 45) return 3;
  if (score >= 25) return 2;
  if (score >= 10) return 1;
  return 0;
};
export * from './placement.ts';
