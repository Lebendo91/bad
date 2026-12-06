import { ACTIVITIES, type ActivityKind, type ChatActionView, ITEMS, type ItemCategory, type RoomId } from '@kokoro/shared';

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

/** Activités proposées depuis un objet touché dans la scène (en plus du menu « Proposer »). */
const OBJECT_ONLY_PROPOSALS: { kind: ActivityKind; label: string; icon: string }[] = [
  { kind: 'relax', label: 'Se détendre', icon: '🛋️' },
  { kind: 'daydream', label: 'Rêvasser', icon: '💭' },
  { kind: 'observe', label: 'Observer de près', icon: '🔍' },
  { kind: 'sleep', label: 'Aller dormir', icon: '😴' },
];

export const proposalFor = (kind: ActivityKind): { kind: ActivityKind; label: string; icon: string } | undefined =>
  SUGGESTIONS.find((s) => s.kind === kind) ?? OBJECT_ONLY_PROPOSALS.find((s) => s.kind === kind);

export const ROOM_ICONS: Record<RoomId, string> = { atelier: '🎨', bedroom: '🛏️', living: '🛋️', kitchen: '🍳', garden: '🌷' };

/** Nom de la pièce avec son article (« depuis la cuisine »). */
export const ROOM_WITH_ARTICLE: Record<RoomId, string> = {
  atelier: "l'atelier",
  bedroom: 'la chambre',
  living: 'le salon',
  kitchen: 'la cuisine',
  garden: 'le jardin',
};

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
  observe: '🔍',
};

/**
 * Narration de l'intention exprimée en conversation. Le texte dit seulement ce qui a été lancé :
 * l'activité se déroule ensuite dans la maison (jamais « c'est fait »).
 */
export function actionNarration(action: ChatActionView, name: string): { icon: string; text: string } {
  const proposal = proposalFor(action.kind);
  const what = (proposal?.label ?? ACTIVITIES[action.kind].label).toLowerCase();
  const item = action.itemId ? ITEMS[action.itemId]?.name.toLowerCase() : undefined;
  if (!action.executed) return { icon: '💭', text: `${name} voulait ${what}, mais ce n'est pas possible maintenant.` };
  return { icon: proposal?.icon ?? ACTIVITY_ICONS[action.kind] ?? '✨', text: `${name} part ${what.replace(/^aller /, '')}${item ? ` (${item})` : ''}.` };
}
