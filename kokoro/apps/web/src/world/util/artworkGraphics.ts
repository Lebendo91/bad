import { ARTWORK_HEIGHT, ARTWORK_WIDTH, type ArtworkDrawing } from '@kokoro/shared';
import type { Graphics } from 'pixi.js';
import { hex } from './color';

/** Commandes M, L, C, Q, Z et nombres d'un chemin produit par `drawArtwork`. */
const TOKEN = /[MLCQZ]|-?\d*\.?\d+(?:e[-+]?\d+)?/g;

/** Trace un chemin SVG (sous-ensemble M, L, C, Q, Z) dans un cadre de destination. */
function tracePath(g: Graphics, d: string, x: number, y: number, sx: number, sy: number): void {
  const tokens = d.match(TOKEN) ?? [];
  let i = 0;
  const px = () => x + Number(tokens[i++]) * sx;
  const py = () => y + Number(tokens[i++]) * sy;
  while (i < tokens.length) {
    switch (tokens[i++]) {
      case 'M':
        g.moveTo(px(), py());
        break;
      case 'L':
        g.lineTo(px(), py());
        break;
      case 'Q': {
        const cx = px();
        const cy = py();
        g.quadraticCurveTo(cx, cy, px(), py());
        break;
      }
      case 'C': {
        const c1x = px();
        const c1y = py();
        const c2x = px();
        const c2y = py();
        g.bezierCurveTo(c1x, c1y, c2x, c2y, px(), py());
        break;
      }
      case 'Z':
        g.closePath();
        break;
      default:
        // Jeton inattendu : on arrête ce chemin plutôt que de dessiner n'importe quoi.
        return;
    }
  }
}

/**
 * Dessine une création (ou ses `count` premières formes, pour un dessin en cours) dans le
 * rectangle (x, y, w, h). Le papier est toujours dessiné, même à 0 forme.
 */
export function paintArtwork(g: Graphics, drawing: ArtworkDrawing, count: number, x: number, y: number, w: number, h: number): void {
  const sx = w / ARTWORK_WIDTH;
  const sy = h / ARTWORK_HEIGHT;
  g.rect(x, y, w, h).fill(hex(drawing.background, 0xfffbf4));
  const n = Math.max(0, Math.min(count, drawing.shapes.length));
  for (let k = 0; k < n; k++) {
    const shape = drawing.shapes[k];
    if (!shape) continue;
    tracePath(g, shape.d, x, y, sx, sy);
    const alpha = shape.opacity ?? 1;
    if (shape.fill) g.fill({ color: hex(shape.fill, 0xffffff), alpha });
    if (shape.stroke) g.stroke({ color: hex(shape.stroke, 0x6b5468), width: shape.strokeWidth * sx, alpha, cap: 'round', join: 'round' });
  }
}
