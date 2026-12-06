import { ITEMS } from '@kokoro/shared';
import { hex } from '../util/color';
import { artChair, artTable, artworkLine, bookshelf, easel, flowerVase, paintPots } from './atelier';
import { cookbook, mangaVolume, pictureBook, sketchbook, starAtlas } from './books';
import { catPoster, cloudRug, fairyLights, giftBox, goldfishBowl, moonClock, mushroomLamp } from './decor';
import { bubbleTea, onigiri, strawberryCake, teaSet } from './food';
import { bed, fridge, kitchenTable, sofa, stove } from './furniture';
import { ball, kite, musicBox, plushBunny, puzzle, radio, telescope, ukulele, watercolorSet } from './hobbies';
import { flowerBed, housePlant, sunflowerPot, wateringCan } from './nature';
import type { ItemArt, ItemDrawer } from './types';

/**
 * Registre itemId → dessin. Ajouter un objet au catalogue = ajouter une entrée ;
 * un identifiant inconnu est dessiné comme un paquet cadeau.
 */
export const ITEM_DRAWERS: Record<string, ItemDrawer> = {
  easel,
  art_table: artTable,
  art_chair: artChair,
  artwork_line: artworkLine,
  paint_pots: paintPots,
  flower_vase: flowerVase,
  bookshelf,
  bed,
  sofa,
  fridge,
  stove,
  kitchen_table: kitchenTable,
  picture_book: pictureBook,
  sketchbook,
  radio,
  watering_can: wateringCan,
  flower_bed: flowerBed,
  ball,
  house_plant: housePlant,
  strawberry_cake: strawberryCake,
  onigiri,
  bubble_tea: bubbleTea,
  tea_set: teaSet,
  manga_volume: mangaVolume,
  star_atlas: starAtlas,
  cookbook,
  watercolor_set: watercolorSet,
  ukulele,
  music_box: musicBox,
  plush_bunny: plushBunny,
  puzzle,
  kite,
  telescope,
  sunflower_pot: sunflowerPot,
  fairy_lights: fairyLights,
  cat_poster: catPoster,
  moon_clock: moonClock,
  mushroom_lamp: mushroomLamp,
  cloud_rug: cloudRug,
  goldfish_bowl: goldfishBowl,
};

export function itemPalette(itemId: string): [number, number] {
  const def = ITEMS[itemId];
  return def ? [hex(def.palette[0]), hex(def.palette[1])] : [0xf4b6c2, 0xfffbf6];
}

export function drawItem(itemId: string): ItemArt {
  const def = ITEMS[itemId] ?? null;
  const drawer = ITEM_DRAWERS[itemId] ?? giftBox;
  return drawer({ id: itemId, def, palette: itemPalette(itemId), mount: def?.mount ?? 'floor' });
}
