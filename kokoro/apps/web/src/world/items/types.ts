import type { ArtworkSubject, ArtworkView, ItemDef, SlotMount } from '@kokoro/shared';
import type { Container } from 'pixi.js';

export interface ItemEnv {
  reduced: boolean;
  /** Heure locale décimale (pour l'horloge lune). */
  hour: number;
  /** Intensité des lumières décoratives, 0 le jour, 1 la nuit. */
  lights: number;
  /** Dessin en cours sur cet objet (chevalet), avec son avancement 0..1 ; sinon null. */
  drawing: { subject: ArtworkSubject; seed: number; progress: number } | null;
  /** Dernières créations terminées, de la plus récente à la plus ancienne. */
  artworks: readonly ArtworkView[];
}

/** Dessin en cours dans le monde, rattaché à l'objet utilisé. */
export interface WorldDrawing {
  objectId: string;
  subject: ArtworkSubject;
  seed: number;
  progress: number;
}

/** Ce que les objets montrent des créations du personnage. */
export interface ArtState {
  drawing: WorldDrawing | null;
  artworks: readonly ArtworkView[];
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
