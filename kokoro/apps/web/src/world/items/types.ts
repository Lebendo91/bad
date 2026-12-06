import type { ItemDef, SlotMount } from '@kokoro/shared';
import type { Container } from 'pixi.js';

export interface ItemEnv {
  reduced: boolean;
  /** Heure locale décimale (pour l'horloge lune). */
  hour: number;
  /** Intensité des lumières décoratives, 0 le jour, 1 la nuit. */
  lights: number;
}

/**
 * Dessin d'un objet. Origine : centre bas pour un objet au sol, centre pour un objet mural.
 * La boîte sert à la zone cliquable, au halo de survol et au point d'ancrage des bulles.
 */
export interface ItemArt {
  body: Container;
  /** Partie dessinée devant le personnage (couette du lit quand il dort). */
  front?: Container;
  /** Lumière dessinée au-dessus du voile de nuit (guirlande, lampe). */
  glow?: Container;
  update?: (t: number, env: ItemEnv) => void;
  setOccupied?: (occupied: boolean) => void;
  anchors?: { seat?: { x: number; y: number }; sleep?: { x: number; y: number } };
  box: { w: number; h: number };
}

export interface ItemDrawContext {
  id: string;
  def: ItemDef | null;
  palette: [number, number];
  mount: SlotMount;
}

export type ItemDrawer = (ctx: ItemDrawContext) => ItemArt;
