import type { SlotSize } from '@kokoro/shared';

/** Monde logique d'une pièce, mis à l'échelle dans le conteneur. */
export const WORLD_W = 1600;
export const WORLD_H = 900;

/** Bas du mur (haut de la plinthe). */
export const WALL_BOTTOM = 600;
/** Ligne où se posent les pieds du personnage. */
export const FLOOR_Y = 760;
/** Ligne où se posent les objets au sol (légèrement derrière le personnage). */
export const ITEM_BASE_Y = 712;
/** Hauteur du centre des objets muraux. */
export const WALL_ITEM_Y = 300;

/**
 * Le décor déborde largement du monde logique pour que les écrans plus hauts
 * ou plus larges que 16:9 ne montrent jamais de bandes vides.
 */
export const BLEED_TOP = -760;
export const BLEED_BOTTOM = 1560;
export const BLEED_SIDE = 420;

/** Encre « prune » de la direction artistique, utilisée pour les contours doux. */
export const INK = 0x5b4b6b;

export const PASTEL = {
  rose: 0xf8c9d8,
  roseDeep: 0xf4b6c2,
  cream: 0xfbf3e4,
  offWhite: 0xfffbf6,
  lavender: 0xd8ccf0,
  lavenderDeep: 0xb9a5e3,
  sky: 0xc9e4f6,
  skyDeep: 0xa9d6e5,
  peach: 0xf9c6a8,
  butter: 0xffe9a8,
  mint: 0xcdebdd,
  leaf: 0xa9d69c,
  wood: 0xe8cba8,
  blush: 0xf4a6ba,
} as const;

/** Encombrement indicatif des objets selon la taille de leur emplacement. */
export const SLOT_BOX: Record<SlotSize, { w: number; h: number }> = {
  small: { w: 110, h: 110 },
  medium: { w: 200, h: 170 },
  large: { w: 400, h: 250 },
};
