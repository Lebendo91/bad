import {
  ACTIVITIES,
  type ActivityKind,
  type ActivityView,
  type AnimationKey,
  type Appearance,
  type ArtworkView,
  type CharacterView,
  creationFor,
  type DayPhase,
  EMOTION_KEYS,
  type Expression,
  INTEREST_TAGS,
  ITEMS,
  NEED_KEYS,
  planTravel,
  ROOM_IDS,
  ROOMS,
  type RoomId,
  type RoomView,
  STARTER_PLACEMENTS,
  slotAccepts,
  TRAIT_KEYS,
  type WorldObjectView,
  type WorldView,
} from '@kokoro/shared';

/** La petite sorcière de départ : cheveux bleus, tenue violette, chapeau pointu. */
export const DEFAULT_APPEARANCE: Appearance = {
  hairStyle: 'bob',
  hairColor: '#8FB8E8',
  eyeColor: '#7A6BC4',
  skinTone: '#FCE3D6',
  outfitColor: '#B9A0E0',
  accentColor: '#F7D774',
  accessory: 'witch_hat',
  outfitStyle: 'witch',
};

/**
 * Trois jeux de décoration : il n'existe que 22 emplacements pour 33 objets,
 * chaque objet du catalogue apparaît donc dans au moins un jeu.
 */
export const DECOR_SETS: { itemId: string; slotId: string }[][] = [
  [
    ...STARTER_PLACEMENTS,
    { itemId: 'plush_bunny', slotId: 'b-floor3' },
    { itemId: 'fairy_lights', slotId: 'b-wall1' },
    { itemId: 'moon_clock', slotId: 'b-wall2' },
    { itemId: 'mushroom_lamp', slotId: 'l-floor3' },
    { itemId: 'cat_poster', slotId: 'l-wall1' },
    { itemId: 'fairy_lights', slotId: 'l-wall2' },
    { itemId: 'bubble_tea', slotId: 'k-floor1' },
    { itemId: 'moon_clock', slotId: 'k-wall1' },
    { itemId: 'cat_poster', slotId: 'k-wall2' },
    { itemId: 'kite', slotId: 'g-floor4' },
  ],
  [
    { itemId: 'bed', slotId: 'b-bed' },
    { itemId: 'cloud_rug', slotId: 'b-floor1' },
    { itemId: 'music_box', slotId: 'b-floor2' },
    { itemId: 'manga_volume', slotId: 'b-floor3' },
    { itemId: 'cat_poster', slotId: 'b-wall1' },
    { itemId: 'fairy_lights', slotId: 'b-wall2' },
    { itemId: 'sofa', slotId: 'l-sofa' },
    { itemId: 'sunflower_pot', slotId: 'l-floor1' },
    { itemId: 'tea_set', slotId: 'l-floor2' },
    { itemId: 'goldfish_bowl', slotId: 'l-floor3' },
    { itemId: 'moon_clock', slotId: 'l-wall1' },
    { itemId: 'fairy_lights', slotId: 'l-wall2' },
    { itemId: 'fridge', slotId: 'k-fridge' },
    { itemId: 'stove', slotId: 'k-stove' },
    { itemId: 'kitchen_table', slotId: 'k-table' },
    { itemId: 'onigiri', slotId: 'k-floor1' },
    { itemId: 'fairy_lights', slotId: 'k-wall1' },
    { itemId: 'moon_clock', slotId: 'k-wall2' },
    { itemId: 'telescope', slotId: 'g-floor1' },
    { itemId: 'sunflower_pot', slotId: 'g-floor2' },
    { itemId: 'ukulele', slotId: 'g-floor3' },
    { itemId: 'star_atlas', slotId: 'g-floor4' },
  ],
  [
    { itemId: 'bed', slotId: 'b-bed' },
    { itemId: 'watercolor_set', slotId: 'b-floor1' },
    { itemId: 'puzzle', slotId: 'b-floor2' },
    { itemId: 'ball', slotId: 'b-floor3' },
    { itemId: 'moon_clock', slotId: 'b-wall1' },
    { itemId: 'cat_poster', slotId: 'b-wall2' },
    { itemId: 'sofa', slotId: 'l-sofa' },
    { itemId: 'cloud_rug', slotId: 'l-floor1' },
    { itemId: 'cookbook', slotId: 'l-floor2' },
    { itemId: 'plush_bunny', slotId: 'l-floor3' },
    { itemId: 'fairy_lights', slotId: 'l-wall1' },
    { itemId: 'cat_poster', slotId: 'l-wall2' },
    { itemId: 'fridge', slotId: 'k-fridge' },
    { itemId: 'stove', slotId: 'k-stove' },
    { itemId: 'kitchen_table', slotId: 'k-table' },
    { itemId: 'strawberry_cake', slotId: 'k-floor1' },
    { itemId: 'cat_poster', slotId: 'k-wall1' },
    { itemId: 'fairy_lights', slotId: 'k-wall2' },
    { itemId: 'flower_bed', slotId: 'g-floor1' },
    { itemId: 'picture_book', slotId: 'g-floor2' },
    { itemId: 'watercolor_set', slotId: 'g-floor3' },
    { itemId: 'watering_can', slotId: 'g-floor4' },
  ],
];

/** Mise en scène d'une animation : pièce, activité, objet utilisé et position. */
export interface AnimationPreset {
  label: string;
  animation: AnimationKey;
  kind: ActivityKind;
  room: RoomId;
  x: number;
  /** Objet à poser (ou réutiliser) sur un emplacement pour l'activité. */
  object?: { slotId: string; itemId: string };
  travel?: 'walk' | 'run';
}

export const PRESETS: Record<string, AnimationPreset> = {
  idle: { label: 'idle', animation: 'idle', kind: 'idle', room: 'living', x: 0.55 },
  idle_bedroom: { label: 'idle (chambre)', animation: 'idle', kind: 'idle', room: 'bedroom', x: 0.58 },
  idle_kitchen: { label: 'idle (cuisine)', animation: 'idle', kind: 'idle', room: 'kitchen', x: 0.5 },
  idle_garden: { label: 'idle (jardin)', animation: 'idle', kind: 'idle', room: 'garden', x: 0.53 },
  walk: { label: 'walk', animation: 'walk', kind: 'explore', room: 'living', x: 0.86, travel: 'walk' },
  run: { label: 'run', animation: 'run', kind: 'explore', room: 'garden', x: 0.9, travel: 'run' },
  sleep: { label: 'sleep (lit)', animation: 'sleep', kind: 'sleep', room: 'bedroom', x: 0.2, object: { slotId: 'b-bed', itemId: 'bed' } },
  wake: { label: 'wake', animation: 'wake', kind: 'idle', room: 'bedroom', x: 0.42 },
  joy: { label: 'joy', animation: 'joy', kind: 'greet_user', room: 'living', x: 0.55 },
  sad: { label: 'sad', animation: 'sad', kind: 'idle', room: 'living', x: 0.55 },
  angry: { label: 'angry', animation: 'angry', kind: 'idle', room: 'kitchen', x: 0.48 },
  surprise: { label: 'surprise', animation: 'surprise', kind: 'idle', room: 'living', x: 0.55 },
  think: { label: 'think', animation: 'think', kind: 'daydream', room: 'garden', x: 0.52 },
  talk: { label: 'talk', animation: 'talk', kind: 'idle', room: 'living', x: 0.55 },
  eat: { label: 'eat (onigiri)', animation: 'eat', kind: 'eat', room: 'kitchen', x: 0.82, object: { slotId: 'k-floor1', itemId: 'onigiri' } },
  drink: { label: 'drink (bubble tea)', animation: 'drink', kind: 'drink', room: 'kitchen', x: 0.82, object: { slotId: 'k-floor1', itemId: 'bubble_tea' } },
  read: { label: 'read', animation: 'read', kind: 'read', room: 'bedroom', x: 0.55, object: { slotId: 'b-floor1', itemId: 'picture_book' } },
  draw: { label: 'draw', animation: 'draw', kind: 'draw', room: 'bedroom', x: 0.6, object: { slotId: 'b-floor2', itemId: 'sketchbook' } },
  play: { label: 'play (ballon)', animation: 'play', kind: 'play', room: 'garden', x: 0.72, object: { slotId: 'g-floor3', itemId: 'ball' } },
  sit: { label: 'sit + musique', animation: 'sit', kind: 'listen_music', room: 'living', x: 0.54, object: { slotId: 'l-floor1', itemId: 'radio' } },
  water: { label: 'water', animation: 'water', kind: 'water_plants', room: 'garden', x: 0.26, object: { slotId: 'g-floor1', itemId: 'flower_bed' } },
  sit_sofa: { label: 'sit (canapé)', animation: 'sit', kind: 'relax', room: 'living', x: 0.32, object: { slotId: 'l-sofa', itemId: 'sofa' } },
  nap_sofa: { label: 'sieste (canapé)', animation: 'sleep', kind: 'nap', room: 'living', x: 0.32, object: { slotId: 'l-sofa', itemId: 'sofa' } },
  cook: { label: 'cook (fourneau)', animation: 'eat', kind: 'cook', room: 'kitchen', x: 0.38, object: { slotId: 'k-stove', itemId: 'stove' } },
  play_ukulele: { label: 'play (ukulélé)', animation: 'play', kind: 'play', room: 'garden', x: 0.56, object: { slotId: 'g-floor3', itemId: 'ukulele' } },
  play_plush: { label: 'play (peluche)', animation: 'play', kind: 'play', room: 'bedroom', x: 0.8, object: { slotId: 'b-floor3', itemId: 'plush_bunny' } },
  read_garden: { label: 'read (jardin)', animation: 'read', kind: 'read', room: 'garden', x: 0.5, object: { slotId: 'g-floor2', itemId: 'picture_book' } },
  stargaze: { label: 'stargaze', animation: 'think', kind: 'stargaze', room: 'garden', x: 0.28, object: { slotId: 'g-floor1', itemId: 'telescope' } },
};

export interface WorldOptions {
  set: number;
  theme?: { room: RoomId; wallpaper?: string; floor?: string };
  ensure?: { slotId: string; itemId: string };
}

function roomOfSlot(slotId: string): RoomId | null {
  for (const id of ROOM_IDS) if (ROOMS[id].slots.some((s) => s.id === slotId)) return id;
  return null;
}

/** Monde factice cohérent : seuls les objets compatibles avec leur emplacement sont posés. */
export function buildWorld(options: WorldOptions): { world: WorldView; rejected: string[] } {
  const placements = new Map<string, string>();
  for (const p of DECOR_SETS[options.set] ?? DECOR_SETS[0] ?? []) placements.set(p.slotId, p.itemId);
  if (options.ensure) placements.set(options.ensure.slotId, options.ensure.itemId);
  const rejected: string[] = [];
  const rooms: RoomView[] = ROOM_IDS.map((id) => {
    const def = ROOMS[id];
    const themed = options.theme?.room === id ? options.theme : undefined;
    return {
      id,
      name: def.name,
      wallpaper: themed?.wallpaper ?? def.defaultWallpaper,
      floor: themed?.floor ?? def.defaultFloor,
      objects: [],
      stored: [],
    };
  });
  let n = 0;
  for (const [slotId, itemId] of placements) {
    const roomId = roomOfSlot(slotId);
    const item = ITEMS[itemId];
    const slot = roomId ? ROOMS[roomId].slots.find((s) => s.id === slotId) : undefined;
    const room = rooms.find((r) => r.id === roomId);
    if (!roomId || !item || !slot || !room) {
      rejected.push(`${itemId}@${slotId}`);
      continue;
    }
    const ok = slot.fixedItemId ? slot.fixedItemId === itemId : slotAccepts(slot, item, roomId);
    if (!ok) {
      rejected.push(`${itemId}@${slotId}`);
      continue;
    }
    const object: WorldObjectView = { id: `obj-${++n}-${itemId}`, itemId, roomId, slotId, usesLeft: item.uses, gifted: false };
    room.objects.push(object);
  }
  // Quelques créations pour la corde à dessins de l'atelier.
  const artworks: ArtworkView[] = [0, 1, 2, 3].map((i) => {
    const c = creationFor(4242, Date.UTC(2026, 11, 1 + i, 15));
    return { id: `art-${i}`, ...c, itemId: 'easel', createdAt: new Date(Date.UTC(2026, 11, 1 + i, 16)).toISOString() };
  });
  return { world: { rooms, artworks }, rejected };
}

export interface CharacterOptions {
  appearance: Appearance;
  expression: Expression;
  phase: DayPhase;
  preset: AnimationPreset;
  world: WorldView;
  /** Point de départ d'un trajet (aller-retour en boucle dans la galerie). */
  travelFrom?: { room: RoomId; x: number };
  travelTo?: { room: RoomId; x: number };
}

const record = <K extends string>(keys: readonly K[], value: (k: K, i: number) => number): Record<K, number> =>
  Object.fromEntries(keys.map((k, i) => [k, value(k, i)])) as Record<K, number>;

export function buildCharacter(o: CharacterOptions): CharacterView {
  const now = Date.now();
  const iso = (ms: number): string => new Date(ms).toISOString();
  const p = o.preset;
  const objectId = p.object ? (o.world.rooms.flatMap((r) => r.objects).find((obj) => obj.slotId === p.object?.slotId)?.id ?? null) : null;

  let activity: ActivityView = {
    id: 'act-gallery',
    kind: p.kind,
    label: ACTIVITIES[p.kind].label,
    roomId: o.travelTo?.room ?? p.room,
    objectId,
    x: o.travelTo?.x ?? p.x,
    animation: p.animation,
    // Un dessin commencé il y a 20 minutes : la toile est aux deux tiers.
    startedAt: iso(p.kind === 'draw' ? now - 20 * 60_000 : now),
    endsAt: iso(p.kind === 'draw' ? now + 10 * 60_000 : now + 30 * 60_000),
    travel: null,
    creation: p.kind === 'draw' ? creationFor(4242, now - 20 * 60_000) : null,
  };
  if (p.travel && o.travelFrom) {
    const plan = planTravel(o.travelFrom.room, o.travelFrom.x, activity.roomId, activity.x, p.travel);
    activity = {
      ...activity,
      // Après le trajet, l'activité « explorer » se joue sur place : on reste en marche.
      startedAt: iso(now + plan.durationMs),
      travel: { fromRoom: o.travelFrom.room, fromX: o.travelFrom.x, departAt: iso(now - 50), arriveAt: iso(now + plan.durationMs), mode: p.travel },
    };
  }

  return {
    id: 'char-gallery',
    name: 'Mochi',
    status: 'alive',
    appearance: o.appearance,
    identity: {
      ageLabel: '7 printemps',
      pronoun: 'iel',
      bio: 'Un petit être tout doux.',
      likes: ['les nuages', 'le thé'],
      dislikes: ['le bruit'],
      dream: 'voir une étoile filante',
      favoriteColor: 'lavande',
      catchphrase: 'Mochi mochi !',
    },
    traits: record(TRAIT_KEYS, (_, i) => 0.3 + ((i * 37) % 50) / 100),
    interests: record(INTEREST_TAGS, (_, i) => 0.2 + ((i * 23) % 60) / 100),
    emotions: record(EMOTION_KEYS, (k) => (k === 'joy' ? 0.7 : 0.2)),
    needs: record(NEED_KEYS, () => 72),
    mood: { label: 'paisible', valence: 0.5, arousal: 0.3, expression: o.expression, dominant: 'joy' },
    activity,
    relationship: { affection: 0.6, trust: 0.5, familiarity: 0.4, level: 3, title: 'Ami·e', daysTogether: 12, streakDays: 4 },
    dayPhase: o.phase,
    createdAt: iso(now - 12 * 86_400_000),
    serverTime: iso(now),
  };
}
