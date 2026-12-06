import { type ActivityKind, ITEMS, type ItemCategory } from '@kokoro/shared';

/** Pictogrammes des objets dans les menus (la scène, elle, dessine les objets). */
const ITEM_ICONS: Record<string, string> = {
  bed: '🛏️',
  sofa: '🛋️',
  fridge: '🧊',
  stove: '🍳',
  kitchen_table: '🪑',
  sketchbook: '📒',
  radio: '📻',
  watering_can: '🚿',
  flower_bed: '🌷',
  ball: '⚽',
  house_plant: '🪴',
  strawberry_cake: '🍰',
  onigiri: '🍙',
  bubble_tea: '🧋',
  tea_set: '🍵',
  manga_volume: '📕',
  star_atlas: '📘',
  cookbook: '📗',
  ukulele: '🎸',
  music_box: '🎶',
  plush_bunny: '🐰',
  puzzle: '🧩',
  kite: '🪁',
  telescope: '🔭',
  sunflower_pot: '🌻',
  fairy_lights: '✨',
  cat_poster: '🐱',
  moon_clock: '🌙',
  mushroom_lamp: '🍄',
  cloud_rug: '☁️',
  goldfish_bowl: '🐠',
};

const CATEGORY_ICONS: Record<ItemCategory, string> = {
  furniture: '🪑',
  food: '🍡',
  drink: '🥤',
  book: '📚',
  art: '🎨',
  toy: '🧸',
  music: '🎵',
  plant: '🌱',
  decor: '🎀',
  tool: '🧰',
};

export const itemIcon = (itemId: string): string => ITEM_ICONS[itemId] ?? CATEGORY_ICONS[ITEMS[itemId]?.category ?? 'decor'];

export const CATEGORY_NAMES: Record<ItemCategory, string> = {
  furniture: 'Meubles',
  food: 'À manger',
  drink: 'À boire',
  book: 'Livres',
  art: 'Art',
  toy: 'Jouets',
  music: 'Musique',
  plant: 'Plantes',
  decor: 'Décoration',
  tool: 'Outils',
};

/** Activités que l'on peut proposer, formulées comme une invitation. */
export const SUGGESTIONS: { kind: ActivityKind; label: string; icon: string }[] = [
  { kind: 'play', label: 'Jouer', icon: '⚽' },
  { kind: 'read', label: 'Lire un livre', icon: '📖' },
  { kind: 'draw', label: 'Dessiner', icon: '🖍️' },
  { kind: 'listen_music', label: 'Écouter de la musique', icon: '🎶' },
  { kind: 'watch_clouds', label: 'Regarder les nuages', icon: '☁️' },
  { kind: 'stargaze', label: 'Observer les étoiles', icon: '🔭' },
  { kind: 'water_plants', label: 'Arroser les plantes', icon: '🪴' },
  { kind: 'cook', label: 'Cuisiner', icon: '🍳' },
  { kind: 'explore', label: 'Explorer', icon: '🧭' },
  { kind: 'eat', label: 'Manger un morceau', icon: '🍙' },
  { kind: 'drink', label: 'Boire quelque chose', icon: '🧃' },
  { kind: 'nap', label: 'Faire une sieste', icon: '💤' },
];

/** Pictogrammes des activités (résumé d'absence). */
export const ACTIVITY_ICONS: Partial<Record<ActivityKind, string>> = {
  sleep: '😴',
  nap: '💤',
  eat: '🍙',
  drink: '🧃',
  read: '📖',
  draw: '🖍️',
  play: '⚽',
  listen_music: '🎶',
  relax: '🛋️',
  watch_clouds: '☁️',
  stargaze: '🔭',
  water_plants: '🪴',
  cook: '🍳',
  explore: '🧭',
  daydream: '💭',
};
