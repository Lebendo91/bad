import { type Container, DisplacementFilter, Sprite, Texture, TilingSprite } from 'pixi.js';

/**
 * Aspect « dessiné à la main », appliqué à toute la scène sans retoucher chaque dessin :
 * - un léger déplacement de l'image (bruit doux, fixe) rend les contours un peu irréguliers,
 *   comme tracés à la plume, de façon identique d'une image à l'autre (pas de tremblement) ;
 * - un grain de papier très discret par-dessus.
 * Les deux textures sont générées une fois, de façon déterministe.
 */

/** Générateur déterministe (mulberry32). */
function rand(seed: number): () => number {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/** Bruit doux : une petite grille aléatoire agrandie avec lissage (canaux R et G = déplacement x et y). */
function wobbleCanvas(): HTMLCanvasElement {
  const cells = 48;
  const small = document.createElement('canvas');
  small.width = cells;
  small.height = cells;
  const ctx = small.getContext('2d');
  if (!ctx) throw new Error('canvas 2D indisponible');
  const r = rand(20261206);
  const img = ctx.createImageData(cells, cells);
  for (let i = 0; i < cells * cells; i++) {
    img.data[i * 4] = 128 + (r() - 0.5) * 200;
    img.data[i * 4 + 1] = 128 + (r() - 0.5) * 200;
    img.data[i * 4 + 2] = 128;
    img.data[i * 4 + 3] = 255;
  }
  ctx.putImageData(img, 0, 0);
  const big = document.createElement('canvas');
  big.width = 512;
  big.height = 512;
  const bctx = big.getContext('2d');
  if (!bctx) throw new Error('canvas 2D indisponible');
  bctx.imageSmoothingEnabled = true;
  bctx.imageSmoothingQuality = 'high';
  bctx.drawImage(small, 0, 0, 512, 512);
  return big;
}

/** Grain de papier : petites fibres claires et sombres, à faible opacité. */
function grainCanvas(): HTMLCanvasElement {
  const size = 192;
  const c = document.createElement('canvas');
  c.width = size;
  c.height = size;
  const ctx = c.getContext('2d');
  if (!ctx) throw new Error('canvas 2D indisponible');
  const r = rand(7);
  for (let i = 0; i < 2600; i++) {
    const dark = r() < 0.55;
    ctx.fillStyle = dark ? `rgba(91, 75, 107, ${0.03 + r() * 0.05})` : `rgba(255, 255, 255, ${0.1 + r() * 0.15})`;
    const x = r() * size;
    const y = r() * size;
    if (r() < 0.12) {
      // Fibre : un petit trait courbe.
      ctx.strokeStyle = ctx.fillStyle;
      ctx.lineWidth = 0.6;
      ctx.beginPath();
      ctx.moveTo(x, y);
      ctx.quadraticCurveTo(x + (r() - 0.5) * 6, y + (r() - 0.5) * 6, x + (r() - 0.5) * 10, y + (r() - 0.5) * 10);
      ctx.stroke();
    } else {
      ctx.fillRect(x, y, 1 + r(), 1 + r());
    }
  }
  return c;
}

export class HandDrawnLook {
  readonly grain: TilingSprite;
  private readonly map: Sprite;
  private readonly filter: DisplacementFilter;

  constructor(
    private readonly stage: Container,
    private readonly target: Container,
  ) {
    this.map = new Sprite(Texture.from(wobbleCanvas()));
    // Le filtre lit la texture ; le sprite lui-même ne doit rien afficher.
    this.map.alpha = 0;
    this.map.eventMode = 'none';
    this.filter = new DisplacementFilter({ sprite: this.map, scale: 2.4 });
    this.grain = new TilingSprite({ texture: Texture.from(grainCanvas()), width: 1, height: 1 });
    this.grain.eventMode = 'none';
    this.grain.label = 'paper-grain';
    this.stage.addChild(this.map, this.grain);
    this.target.filters = [this.filter];
  }

  resize(width: number, height: number): void {
    // Une longueur d'onde du bruit ≈ 25 px d'écran, quelle que soit la taille du canevas.
    this.map.width = Math.max(width, height) * 1.0;
    this.map.height = Math.max(width, height) * 1.0;
    this.grain.width = width;
    this.grain.height = height;
  }

  destroy(): void {
    this.target.filters = [];
    this.filter.destroy();
    this.map.destroy({ texture: true, textureSource: true });
    this.grain.destroy({ texture: true, textureSource: true });
  }
}
