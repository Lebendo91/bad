import { describe, expect, it } from 'vitest';
import { ARTWORK_SUBJECTS } from './artwork.ts';
import { artworkShapesAt, drawArtwork } from './artworkDrawing.ts';

/** Découpe un chemin en commandes et vérifie l'arité de chacune (M/L : 2, Q : 4, C : 6, Z : 0). */
function parsePath(d: string): { ok: boolean; reason?: string; coords: number[] } {
  const arity: Record<string, number> = { M: 2, L: 2, Q: 4, C: 6, Z: 0 };
  const tokens = d.match(/[A-Za-z]|-?\d*\.?\d+(?:e[-+]?\d+)?/g) ?? [];
  const coords: number[] = [];
  let i = 0;
  let first = true;
  while (i < tokens.length) {
    const cmd = tokens[i] as string;
    const n = arity[cmd];
    if (n === undefined) return { ok: false, reason: `commande interdite : ${cmd}`, coords };
    if (first && cmd !== 'M') return { ok: false, reason: 'le chemin ne commence pas par M', coords };
    first = false;
    for (let k = 1; k <= n; k++) {
      const v = Number(tokens[i + k]);
      if (!Number.isFinite(v)) return { ok: false, reason: `argument invalide après ${cmd}`, coords };
      coords.push(v);
    }
    i += n + 1;
  }
  return { ok: tokens.length > 0, coords };
}

describe('drawArtwork', () => {
  it('est déterministe pour chaque sujet', () => {
    for (const subject of ARTWORK_SUBJECTS) {
      for (const seed of [0, 1, 42, 987654321, 0xffffffff]) {
        expect(drawArtwork(subject, seed)).toEqual(drawArtwork(subject, seed));
      }
    }
  });

  it('varie avec la graine', () => {
    for (const subject of ARTWORK_SUBJECTS) {
      const variants = new Set([1, 2, 3, 4, 5].map((seed) => JSON.stringify(drawArtwork(subject, seed))));
      expect(variants.size).toBeGreaterThanOrEqual(4);
    }
  });

  it('produit des dessins non vides, de 15 à 60 formes, aux chemins valides', () => {
    for (const subject of ARTWORK_SUBJECTS) {
      for (let seed = 0; seed < 40; seed++) {
        const drawing = drawArtwork(subject, seed * 7919 + 13);
        expect(drawing.background).toMatch(/^#[0-9A-F]{6}$/i);
        expect(drawing.shapes.length, `${subject}/${seed}`).toBeGreaterThanOrEqual(15);
        expect(drawing.shapes.length, `${subject}/${seed}`).toBeLessThanOrEqual(60);
        for (const shape of drawing.shapes) {
          const parsed = parsePath(shape.d);
          expect(parsed.ok, `${subject}/${seed} : ${parsed.reason ?? ''} ${shape.d}`).toBe(true);
          for (const v of parsed.coords) {
            expect(v).toBeGreaterThan(-40);
            expect(v).toBeLessThan(200);
          }
          expect(shape.fill !== null || shape.stroke !== null).toBe(true);
          if (shape.fill) expect(shape.fill).toMatch(/^#[0-9A-F]{6}$/i);
          if (shape.stroke) {
            expect(shape.stroke).toMatch(/^#[0-9A-F]{6}$/i);
            expect(shape.strokeWidth).toBeGreaterThan(0);
          }
          if (shape.opacity !== undefined) {
            expect(shape.opacity).toBeGreaterThan(0);
            expect(shape.opacity).toBeLessThanOrEqual(1);
          }
        }
      }
    }
  });

  it("ouvre le dessin par un lavis et n'utilise jamais de noir", () => {
    for (const subject of ARTWORK_SUBJECTS) {
      const drawing = drawArtwork(subject, 2024);
      expect(drawing.shapes[0]?.stroke).toBeNull();
      const colors = drawing.shapes.flatMap((s) => [s.fill, s.stroke]).filter((c): c is string => c !== null);
      expect(colors.map((c) => c.toUpperCase())).not.toContain('#000000');
    }
  });

  it("révèle les formes dans l'ordre selon l'avancement", () => {
    const drawing = drawArtwork('cat_swing', 7);
    expect(artworkShapesAt(drawing, 0)).toBe(0);
    expect(artworkShapesAt(drawing, 1)).toBe(drawing.shapes.length);
    expect(artworkShapesAt(drawing, 2)).toBe(drawing.shapes.length);
    expect(artworkShapesAt(drawing, Number.NaN)).toBe(0);
    expect(artworkShapesAt(drawing, 0.5)).toBe(Math.round(drawing.shapes.length / 2));
  });
});
