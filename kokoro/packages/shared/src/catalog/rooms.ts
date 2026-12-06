import type { RoomId } from '../types.ts';

export type SlotMount = 'floor' | 'wall';
export type SlotSize = 'small' | 'medium' | 'large';

export interface RoomSlot {
  id: string;
  /** Position horizontale normalisée du centre de l'emplacement. */
  x: number;
  mount: SlotMount;
  size: SlotSize;
  /** Emplacement réservé à un meuble fixe (lit, frigo…). */
  fixedItemId?: string;
}

export interface RoomDef {
  id: RoomId;
  name: string;
  /** Ordre sur la « ligne » de la maison : sert au calcul des trajets. */
  order: number;
  defaultWallpaper: string;
  defaultFloor: string;
  slots: RoomSlot[];
  /** Positions où le personnage peut flâner sans objet. */
  idleSpots: number[];
  outdoor: boolean;
}

export const ROOMS: Record<RoomId, RoomDef> = {
  /** L'atelier : la pièce principale, à gauche de la chambre sur la « ligne » de la maison. */
  atelier: {
    id: 'atelier',
    name: 'Atelier',
    order: -1,
    defaultWallpaper: 'watercolor_wash',
    defaultFloor: 'painted_boards',
    outdoor: false,
    idleSpots: [0.4, 0.52, 0.68],
    slots: [
      { id: 'a-table', x: 0.2, mount: 'floor', size: 'large', fixedItemId: 'art_table' },
      { id: 'a-chair', x: 0.34, mount: 'floor', size: 'small', fixedItemId: 'art_chair' },
      { id: 'a-floor1', x: 0.45, mount: 'floor', size: 'small' },
      { id: 'a-easel', x: 0.6, mount: 'floor', size: 'large', fixedItemId: 'easel' },
      { id: 'a-floor2', x: 0.76, mount: 'floor', size: 'small' },
      { id: 'a-shelf', x: 0.89, mount: 'floor', size: 'medium' },
      { id: 'a-line', x: 0.22, mount: 'wall', size: 'medium', fixedItemId: 'artwork_line' },
      { id: 'a-wall1', x: 0.5, mount: 'wall', size: 'small' },
      { id: 'a-wall2', x: 0.8, mount: 'wall', size: 'small' },
    ],
  },
  bedroom: {
    id: 'bedroom',
    name: 'Chambre',
    order: 0,
    defaultWallpaper: 'lavender_dots',
    defaultFloor: 'wood_light',
    outdoor: false,
    idleSpots: [0.4, 0.55, 0.7],
    slots: [
      { id: 'b-bed', x: 0.2, mount: 'floor', size: 'large', fixedItemId: 'bed' },
      { id: 'b-floor1', x: 0.47, mount: 'floor', size: 'medium' },
      { id: 'b-floor2', x: 0.68, mount: 'floor', size: 'medium' },
      { id: 'b-floor3', x: 0.88, mount: 'floor', size: 'small' },
      { id: 'b-wall1', x: 0.42, mount: 'wall', size: 'small' },
      { id: 'b-wall2', x: 0.8, mount: 'wall', size: 'small' },
    ],
  },
  living: {
    id: 'living',
    name: 'Salon',
    order: 1,
    defaultWallpaper: 'cream_stripes',
    defaultFloor: 'wood_warm',
    outdoor: false,
    idleSpots: [0.5, 0.62, 0.78],
    slots: [
      { id: 'l-sofa', x: 0.32, mount: 'floor', size: 'large', fixedItemId: 'sofa' },
      { id: 'l-floor1', x: 0.62, mount: 'floor', size: 'medium' },
      { id: 'l-floor2', x: 0.84, mount: 'floor', size: 'small' },
      { id: 'l-floor3', x: 0.1, mount: 'floor', size: 'small' },
      { id: 'l-wall1', x: 0.3, mount: 'wall', size: 'small' },
      { id: 'l-wall2', x: 0.75, mount: 'wall', size: 'small' },
    ],
  },
  kitchen: {
    id: 'kitchen',
    name: 'Cuisine',
    order: 2,
    defaultWallpaper: 'sky_tiles',
    defaultFloor: 'checker_cream',
    outdoor: false,
    idleSpots: [0.45, 0.55, 0.82],
    slots: [
      { id: 'k-fridge', x: 0.1, mount: 'floor', size: 'large', fixedItemId: 'fridge' },
      { id: 'k-stove', x: 0.3, mount: 'floor', size: 'large', fixedItemId: 'stove' },
      { id: 'k-table', x: 0.66, mount: 'floor', size: 'large', fixedItemId: 'kitchen_table' },
      { id: 'k-floor1', x: 0.9, mount: 'floor', size: 'small' },
      { id: 'k-wall1', x: 0.47, mount: 'wall', size: 'small' },
      { id: 'k-wall2', x: 0.82, mount: 'wall', size: 'small' },
    ],
  },
  garden: {
    id: 'garden',
    name: 'Jardin',
    order: 3,
    defaultWallpaper: 'sky',
    defaultFloor: 'grass',
    outdoor: true,
    idleSpots: [0.35, 0.55, 0.7],
    slots: [
      { id: 'g-floor1', x: 0.18, mount: 'floor', size: 'medium' },
      { id: 'g-floor2', x: 0.42, mount: 'floor', size: 'medium' },
      { id: 'g-floor3', x: 0.64, mount: 'floor', size: 'medium' },
      { id: 'g-floor4', x: 0.86, mount: 'floor', size: 'small' },
    ],
  },
};

export const ROOM_LIST: RoomDef[] = Object.values(ROOMS).sort((a, b) => a.order - b.order);

/** Complément de lieu pour la narration (« Mochi lit au salon »). */
export const ROOM_IN: Record<RoomId, string> = {
  atelier: "dans l'atelier",
  bedroom: 'dans la chambre',
  living: 'au salon',
  kitchen: 'dans la cuisine',
  garden: 'au jardin',
};

export const WALLPAPERS: Record<
  string,
  { name: string; base: string; accent: string; pattern: 'dots' | 'stripes' | 'tiles' | 'plain' | 'hearts' | 'sky' | 'wash' }
> = {
  watercolor_wash: { name: 'Lavis aquarelle', base: '#F7EFE3', accent: '#EBDDF2', pattern: 'wash' },
  lavender_dots: { name: 'Pois lavande', base: '#E9E1F7', accent: '#D8CCF0', pattern: 'dots' },
  cream_stripes: { name: 'Rayures crème', base: '#FBF3E4', accent: '#F4E6CC', pattern: 'stripes' },
  sky_tiles: { name: 'Carreaux ciel', base: '#E3F1FA', accent: '#CFE6F5', pattern: 'tiles' },
  peach_plain: { name: 'Pêche douce', base: '#FDE7DC', accent: '#F9D5C3', pattern: 'plain' },
  rose_hearts: { name: 'Petits cœurs', base: '#FCE4EC', accent: '#F8C9D8', pattern: 'hearts' },
  mint_stripes: { name: 'Rayures menthe', base: '#E4F5EE', accent: '#CDEBDD', pattern: 'stripes' },
  sky: { name: 'Ciel', base: '#CFE8FA', accent: '#FFFFFF', pattern: 'sky' },
};

export const FLOORS: Record<string, { name: string; base: string; accent: string }> = {
  painted_boards: { name: 'Planches tachées de peinture', base: '#EAD7BE', accent: '#DCC4A6' },
  wood_light: { name: 'Bois clair', base: '#EBD9C2', accent: '#DFC8AC' },
  wood_warm: { name: 'Bois miel', base: '#E8CBA8', accent: '#DBB993' },
  checker_cream: { name: 'Damier crème', base: '#F7EEDF', accent: '#EADCC6' },
  rose_carpet: { name: 'Moquette rose', base: '#F6D6DF', accent: '#EFC3CF' },
  lavender_carpet: { name: 'Moquette lavande', base: '#DED3F0', accent: '#CFC1E8' },
  grass: { name: 'Herbe', base: '#BFE3B4', accent: '#A9D69C' },
};

/** Thèmes disponibles par pièce (le jardin garde son ciel). */
export const ROOM_THEME_OPTIONS: Record<RoomId, { wallpapers: string[]; floors: string[] }> = {
  atelier: {
    wallpapers: ['watercolor_wash', 'cream_stripes', 'peach_plain', 'lavender_dots', 'mint_stripes'],
    floors: ['painted_boards', 'wood_light', 'wood_warm', 'checker_cream'],
  },
  bedroom: {
    wallpapers: ['lavender_dots', 'rose_hearts', 'peach_plain', 'mint_stripes', 'cream_stripes'],
    floors: ['wood_light', 'lavender_carpet', 'rose_carpet', 'wood_warm'],
  },
  living: {
    wallpapers: ['cream_stripes', 'peach_plain', 'mint_stripes', 'lavender_dots', 'rose_hearts'],
    floors: ['wood_warm', 'wood_light', 'rose_carpet', 'lavender_carpet'],
  },
  kitchen: {
    wallpapers: ['sky_tiles', 'mint_stripes', 'peach_plain', 'cream_stripes'],
    floors: ['checker_cream', 'wood_light', 'wood_warm'],
  },
  garden: { wallpapers: ['sky'], floors: ['grass'] },
};
