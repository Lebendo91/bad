import type { ActivityKind, InterestTag, RoomId } from '../types.ts';
import type { SlotMount, SlotSize } from './rooms.ts';

export type ItemCategory = 'furniture' | 'food' | 'drink' | 'book' | 'art' | 'toy' | 'music' | 'plant' | 'decor' | 'tool';

export interface ItemDef {
  id: string;
  name: string;
  description: string;
  category: ItemCategory;
  /** Où l'objet peut être posé. Vide = non posable (consommable offert directement). */
  rooms: RoomId[];
  mount: SlotMount;
  size: SlotSize;
  /** Meuble fixe : ni déplaçable ni rangeable. */
  fixed: boolean;
  /** Nombre d'utilisations avant épuisement (null = illimité). */
  uses: number | null;
  /** Activités rendues possibles par l'objet. */
  affords: ActivityKind[];
  /** Centres d'intérêt nourris par l'objet (0..1). */
  interests: Partial<Record<InterestTag, number>>;
  /** Attrait de base comme cadeau (0..1), modulé ensuite par la personnalité. */
  giftAppeal: number;
  /** Prix en étoiles (0 = objet de départ ou de récompense). */
  price: number;
  /** Niveau de relation requis pour l'apparaître en boutique. */
  unlockLevel: number;
  palette: [string, string];
}

const item = (def: Omit<ItemDef, 'fixed' | 'uses' | 'unlockLevel'> & Partial<Pick<ItemDef, 'fixed' | 'uses' | 'unlockLevel'>>): ItemDef => ({
  fixed: false,
  uses: null,
  unlockLevel: 0,
  ...def,
});

export const ITEMS: Record<string, ItemDef> = Object.fromEntries(
  [
    // — Meubles fixes —
    item({ id: 'bed', name: 'Lit douillet', description: 'Un lit moelleux avec une couette rose.', category: 'furniture', rooms: ['bedroom'], mount: 'floor', size: 'large', fixed: true, affords: ['sleep', 'nap'], interests: {}, giftAppeal: 0, price: 0, palette: ['#F8C9D8', '#FFFFFF'] }),
    item({ id: 'sofa', name: 'Canapé pêche', description: 'Parfait pour se lover et rêvasser.', category: 'furniture', rooms: ['living'], mount: 'floor', size: 'large', fixed: true, affords: ['relax', 'nap', 'daydream'], interests: {}, giftAppeal: 0, price: 0, palette: ['#F9C6A8', '#FDE7DC'] }),
    item({ id: 'fridge', name: 'Réfrigérateur', description: 'Toujours un petit quelque chose à grignoter.', category: 'furniture', rooms: ['kitchen'], mount: 'floor', size: 'large', fixed: true, affords: ['eat', 'drink'], interests: {}, giftAppeal: 0, price: 0, palette: ['#E3F1FA', '#B9D9EE'] }),
    item({ id: 'stove', name: 'Petite cuisinière', description: 'Pour préparer des choses qui sentent bon.', category: 'furniture', rooms: ['kitchen'], mount: 'floor', size: 'large', fixed: true, affords: ['cook'], interests: { cooking: 0.3 }, giftAppeal: 0, price: 0, palette: ['#FFFFFF', '#F4B6C2'] }),
    item({ id: 'kitchen_table', name: 'Table de cuisine', description: 'On y mange, on y papote.', category: 'furniture', rooms: ['kitchen'], mount: 'floor', size: 'large', fixed: true, affords: ['eat', 'drink', 'draw'], interests: {}, giftAppeal: 0, price: 0, palette: ['#E8CBA8', '#FBF3E4'] }),

    // — Objets de départ —
    item({ id: 'picture_book', name: "Livre d'images", description: 'Un vieux livre plein de dragons gentils.', category: 'book', rooms: ['bedroom', 'living', 'garden'], mount: 'floor', size: 'small', affords: ['read'], interests: { reading: 0.5 }, giftAppeal: 0.5, price: 0, palette: ['#B9A5E3', '#FCE4EC'] }),
    item({ id: 'sketchbook', name: 'Carnet de croquis', description: 'Quelques pages déjà griffonnées.', category: 'art', rooms: ['bedroom', 'living', 'kitchen', 'garden'], mount: 'floor', size: 'small', affords: ['draw'], interests: { drawing: 0.5 }, giftAppeal: 0.5, price: 0, palette: ['#FDE7DC', '#F4B6C2'] }),
    item({ id: 'radio', name: 'Petite radio', description: 'Elle grésille un peu, mais joue de jolies mélodies.', category: 'music', rooms: ['living', 'bedroom', 'kitchen'], mount: 'floor', size: 'small', affords: ['listen_music'], interests: { music: 0.5 }, giftAppeal: 0.5, price: 0, palette: ['#C9E4F6', '#F9C6A8'] }),
    item({ id: 'watering_can', name: 'Arrosoir', description: 'Pour que les fleurs gardent le sourire.', category: 'tool', rooms: ['garden'], mount: 'floor', size: 'small', affords: ['water_plants'], interests: { nature: 0.5 }, giftAppeal: 0.3, price: 0, palette: ['#A9D6E5', '#FFFFFF'] }),
    item({ id: 'flower_bed', name: 'Parterre de fleurs', description: 'Des pâquerettes et des tulipes pastel.', category: 'plant', rooms: ['garden'], mount: 'floor', size: 'medium', affords: ['water_plants', 'daydream'], interests: { nature: 0.6 }, giftAppeal: 0.4, price: 0, palette: ['#F8C9D8', '#FFE9A8'] }),
    item({ id: 'ball', name: 'Ballon', description: 'Un ballon rebondissant à pois.', category: 'toy', rooms: ['garden', 'living', 'bedroom'], mount: 'floor', size: 'small', affords: ['play'], interests: { games: 0.5 }, giftAppeal: 0.5, price: 0, palette: ['#F9C6A8', '#FFFFFF'] }),
    item({ id: 'house_plant', name: 'Plante verte', description: 'Elle s\'appelle Monsieur Feuille.', category: 'plant', rooms: ['living', 'bedroom', 'kitchen'], mount: 'floor', size: 'small', affords: ['water_plants'], interests: { nature: 0.3 }, giftAppeal: 0.3, price: 0, palette: ['#A9D69C', '#F4E6CC'] }),

    // — Boutique : nourriture et boissons (consommables) —
    item({ id: 'strawberry_cake', name: 'Gâteau aux fraises', description: 'Moelleux, crémeux, irrésistible.', category: 'food', rooms: ['kitchen'], mount: 'floor', size: 'small', uses: 1, affords: ['eat'], interests: { cooking: 0.2 }, giftAppeal: 0.85, price: 12, palette: ['#FCE4EC', '#E57373'] }),
    item({ id: 'onigiri', name: 'Onigiri', description: 'Un triangle de riz avec un petit sourire.', category: 'food', rooms: ['kitchen'], mount: 'floor', size: 'small', uses: 1, affords: ['eat'], interests: {}, giftAppeal: 0.6, price: 6, palette: ['#FFFFFF', '#37474F'] }),
    item({ id: 'bubble_tea', name: 'Bubble tea', description: 'Thé au lait et perles de tapioca.', category: 'drink', rooms: ['kitchen'], mount: 'floor', size: 'small', uses: 1, affords: ['drink'], interests: {}, giftAppeal: 0.75, price: 8, palette: ['#E8D5C4', '#6D4C41'] }),
    item({ id: 'tea_set', name: 'Service à thé', description: 'Des tasses fleuries pour des pauses sereines.', category: 'drink', rooms: ['living', 'kitchen'], mount: 'floor', size: 'small', affords: ['drink', 'relax'], interests: { cooking: 0.2 }, giftAppeal: 0.55, price: 18, palette: ['#FFFFFF', '#B9A5E3'] }),

    // — Boutique : livres —
    item({ id: 'manga_volume', name: 'Tome de manga', description: 'Le tome 1 d\'une saga de chats samouraïs.', category: 'book', rooms: ['bedroom', 'living', 'garden'], mount: 'floor', size: 'small', affords: ['read'], interests: { reading: 0.7, games: 0.1 }, giftAppeal: 0.7, price: 15, palette: ['#FFFFFF', '#F06292'] }),
    item({ id: 'star_atlas', name: 'Atlas des étoiles', description: 'Toutes les constellations, avec des schémas.', category: 'book', rooms: ['bedroom', 'living', 'garden'], mount: 'floor', size: 'small', affords: ['read'], interests: { stars: 0.8, reading: 0.4 }, giftAppeal: 0.6, price: 20, palette: ['#3F3D7A', '#FFE9A8'], unlockLevel: 1 }),
    item({ id: 'cookbook', name: 'Livre de recettes', description: '« Les douceurs de grand-mère Usagi ».', category: 'book', rooms: ['kitchen', 'living'], mount: 'floor', size: 'small', affords: ['read', 'cook'], interests: { cooking: 0.8, reading: 0.3 }, giftAppeal: 0.55, price: 18, palette: ['#FDE7DC', '#F9A825'] }),

    // — Boutique : création, musique, jeux —
    item({ id: 'watercolor_set', name: "Boîte d'aquarelle", description: 'Douze couleurs pastel et un pinceau tout doux.', category: 'art', rooms: ['bedroom', 'living', 'garden'], mount: 'floor', size: 'small', affords: ['draw'], interests: { drawing: 0.9 }, giftAppeal: 0.7, price: 22, palette: ['#FFFFFF', '#81D4FA'] }),
    item({ id: 'ukulele', name: 'Ukulélé', description: 'Quatre cordes pour des chansons ensoleillées.', category: 'music', rooms: ['bedroom', 'living', 'garden'], mount: 'floor', size: 'small', affords: ['listen_music', 'play'], interests: { music: 0.9 }, giftAppeal: 0.7, price: 28, palette: ['#E8CBA8', '#8D6E63'], unlockLevel: 1 }),
    item({ id: 'music_box', name: 'Boîte à musique', description: 'Une petite danseuse tourne quand on l\'ouvre.', category: 'music', rooms: ['bedroom', 'living'], mount: 'floor', size: 'small', affords: ['listen_music', 'daydream'], interests: { music: 0.6 }, giftAppeal: 0.65, price: 16, palette: ['#F8C9D8', '#FFE9A8'] }),
    item({ id: 'plush_bunny', name: 'Lapin en peluche', description: 'Très doux, idéal pour les câlins.', category: 'toy', rooms: ['bedroom', 'living'], mount: 'floor', size: 'small', affords: ['play', 'relax'], interests: { games: 0.3 }, giftAppeal: 0.8, price: 14, palette: ['#FFFFFF', '#F8C9D8'] }),
    item({ id: 'puzzle', name: 'Puzzle de 500 pièces', description: 'Un paysage de montagne au lever du soleil.', category: 'toy', rooms: ['living', 'bedroom', 'kitchen'], mount: 'floor', size: 'small', affords: ['play'], interests: { games: 0.7 }, giftAppeal: 0.5, price: 12, palette: ['#C9E4F6', '#A9D69C'] }),
    item({ id: 'kite', name: 'Cerf-volant', description: 'Un poisson-volant qui danse dans le vent.', category: 'toy', rooms: ['garden'], mount: 'floor', size: 'small', affords: ['play'], interests: { games: 0.5, nature: 0.3 }, giftAppeal: 0.6, price: 16, palette: ['#F9C6A8', '#81D4FA'] }),
    item({ id: 'telescope', name: 'Télescope', description: 'Pour compter les étoiles une à une.', category: 'tool', rooms: ['garden'], mount: 'floor', size: 'medium', affords: ['stargaze'], interests: { stars: 1 }, giftAppeal: 0.7, price: 40, palette: ['#3F3D7A', '#E3F1FA'], unlockLevel: 2 }),
    item({ id: 'sunflower_pot', name: 'Pot de tournesols', description: 'Ils suivent le soleil, et parfois ton compagnon.', category: 'plant', rooms: ['garden', 'living', 'kitchen'], mount: 'floor', size: 'medium', affords: ['water_plants', 'daydream'], interests: { nature: 0.8 }, giftAppeal: 0.6, price: 14, palette: ['#FFE082', '#8D6E63'] }),

    // — Boutique : décoration —
    item({ id: 'fairy_lights', name: 'Guirlande lumineuse', description: 'De petites étoiles qui scintillent le soir.', category: 'decor', rooms: ['bedroom', 'living', 'kitchen'], mount: 'wall', size: 'small', affords: ['daydream'], interests: {}, giftAppeal: 0.5, price: 15, palette: ['#FFE9A8', '#B9A5E3'] }),
    item({ id: 'cat_poster', name: 'Affiche de chat', description: 'Un chat qui fait la sieste sur un nuage.', category: 'decor', rooms: ['bedroom', 'living', 'kitchen'], mount: 'wall', size: 'small', affords: ['daydream'], interests: { drawing: 0.2 }, giftAppeal: 0.45, price: 10, palette: ['#FCE4EC', '#9E9E9E'] }),
    item({ id: 'moon_clock', name: 'Horloge lune', description: 'Elle fait tic-tac très doucement.', category: 'decor', rooms: ['bedroom', 'living', 'kitchen'], mount: 'wall', size: 'small', affords: [], interests: { stars: 0.2 }, giftAppeal: 0.35, price: 12, palette: ['#FFE9A8', '#B9A5E3'] }),
    item({ id: 'mushroom_lamp', name: 'Lampe champignon', description: 'Une lueur rose pour les nuits paisibles.', category: 'decor', rooms: ['bedroom', 'living'], mount: 'floor', size: 'small', affords: ['daydream'], interests: {}, giftAppeal: 0.5, price: 16, palette: ['#F48FB1', '#FFF8E1'] }),
    item({ id: 'cloud_rug', name: 'Tapis nuage', description: 'On a l\'impression de marcher dans le ciel.', category: 'decor', rooms: ['bedroom', 'living'], mount: 'floor', size: 'medium', affords: ['relax'], interests: {}, giftAppeal: 0.4, price: 18, palette: ['#FFFFFF', '#C9E4F6'] }),
    item({ id: 'goldfish_bowl', name: 'Bocal à poisson rouge', description: 'Bulle, le poisson, est très bavard (pas vraiment).', category: 'decor', rooms: ['living', 'kitchen', 'bedroom'], mount: 'floor', size: 'small', affords: ['daydream', 'explore'], interests: { nature: 0.4 }, giftAppeal: 0.6, price: 24, palette: ['#C9E4F6', '#FF8A65'], unlockLevel: 1 }),
  ].map((d) => [d.id, d]),
);

/** Objets posés automatiquement à l'adoption, par emplacement. */
export const STARTER_PLACEMENTS: { itemId: string; slotId: string }[] = [
  { itemId: 'bed', slotId: 'b-bed' },
  { itemId: 'picture_book', slotId: 'b-floor1' },
  { itemId: 'sketchbook', slotId: 'b-floor2' },
  { itemId: 'sofa', slotId: 'l-sofa' },
  { itemId: 'radio', slotId: 'l-floor1' },
  { itemId: 'house_plant', slotId: 'l-floor2' },
  { itemId: 'fridge', slotId: 'k-fridge' },
  { itemId: 'stove', slotId: 'k-stove' },
  { itemId: 'kitchen_table', slotId: 'k-table' },
  { itemId: 'flower_bed', slotId: 'g-floor1' },
  { itemId: 'watering_can', slotId: 'g-floor2' },
  { itemId: 'ball', slotId: 'g-floor3' },
];

/** Petit inventaire de bienvenue, pour pouvoir offrir un cadeau dès le premier jour. */
export const STARTER_INVENTORY: { itemId: string; quantity: number }[] = [
  { itemId: 'onigiri', quantity: 2 },
  { itemId: 'manga_volume', quantity: 1 },
];

export const getItem = (id: string): ItemDef => {
  const def = ITEMS[id];
  if (!def) throw new Error(`Objet inconnu : ${id}`);
  return def;
};
