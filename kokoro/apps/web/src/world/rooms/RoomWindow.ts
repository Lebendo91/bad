import { Container, FillGradient, Graphics } from 'pixi.js';
import { skyAt } from '../time/sky';
import { lighten, mix, outlineOf, shade } from '../util/color';
import { blobs, cloudBlobs, line, paint, softStar } from '../util/shapes';

export interface WindowSpec {
  x: number;
  y: number;
  w: number;
  h: number;
  shape: 'arch' | 'rect' | 'round';
  panes: 'cross' | 'grid';
  curtain: number;
  curtainStyle: 'tied' | 'valance' | 'cafe';
}

/** Fenêtre dont le ciel suit l'heure locale (dégradé, soleil, lune, étoiles, nuage). */
export class RoomWindow {
  readonly view = new Container({ label: 'window' });
  private readonly skyLayer = new Container();
  /** Ce qui est loin (astres, nuage, collines) : décalé pour la parallaxe, le ciel reste fixe. */
  private readonly far = new Container();
  private readonly hills = new Graphics();
  private readonly sky = new Graphics();
  private readonly sun = new Graphics();
  private readonly moon = new Graphics();
  private readonly stars = new Graphics();
  private readonly cloud = new Graphics();
  private gradient: FillGradient | null = null;
  private lastHour = Number.NaN;

  constructor(private readonly spec: WindowSpec) {
    const { x, y, w, h } = spec;
    const mask = this.glass(new Graphics()).fill(0xffffff);
    this.far.addChild(this.stars, this.sun, this.moon, this.cloud, this.hills);
    this.skyLayer.addChild(this.sky, this.far, mask);
    // Collines lointaines au bas de la fenêtre, plus larges que la vitre pour la parallaxe.
    this.hills
      .moveTo(x - 80, y + h + 10)
      .quadraticCurveTo(x + w * 0.2, y + h * 0.72, x + w * 0.55, y + h * 0.86)
      .quadraticCurveTo(x + w * 0.85, y + h * 0.7, x + w + 80, y + h * 0.84)
      .lineTo(x + w + 80, y + h + 10)
      .closePath()
      .fill({ color: 0xc9e6bd, alpha: 0.9 });
    this.hills
      .moveTo(x - 80, y + h + 10)
      .quadraticCurveTo(x + w * 0.4, y + h * 0.82, x + w + 80, y + h * 0.93)
      .lineTo(x + w + 80, y + h + 10)
      .closePath()
      .fill({ color: 0xb7dcae, alpha: 0.95 });
    this.skyLayer.mask = mask;

    this.sun.circle(0, 0, 34).fill({ color: 0xfff6d6, alpha: 0.5 });
    this.sun
      .circle(0, 0, 22)
      .fill(0xffe9a8)
      .stroke(line(0xf6cf7a, 2.4, 0.9));
    this.moon.circle(0, 0, 20).fill(0xfff6d6);
    this.moon.circle(9, -5, 17).fill({ color: 0x3a3a73, alpha: 1 });
    for (let i = 0; i < 10; i++) {
      const sx = x + ((i * 53) % w);
      const sy = y + 16 + ((i * 37) % (h * 0.6));
      if (i % 3 === 0) softStar(this.stars, sx, sy, 5).fill(0xfff6d6);
      else this.stars.circle(sx, sy, 1.8).fill(0xfff6d6);
    }
    blobs(this.cloud, cloudBlobs(0, 0, 70, 30), 0xffffff, null, 0);

    const frame = new Graphics();
    this.glass(frame).stroke(line(0xfffbf6, 18, 1));
    this.glass(frame).stroke(line(0xd9cfe0, 2.4, 0.9));
    const cx = x + w / 2;
    if (spec.panes === 'cross') {
      frame.moveTo(cx, y + 6).lineTo(cx, y + h - 4);
      frame.moveTo(x + 4, y + h * 0.55).lineTo(x + w - 4, y + h * 0.55);
    } else {
      frame.moveTo(cx, y + 6).lineTo(cx, y + h - 4);
      frame.moveTo(x + 4, y + h / 2).lineTo(x + w - 4, y + h / 2);
      frame.moveTo(x + w / 4, y + 6).lineTo(x + w / 4, y + h - 4);
      frame.moveTo(x + (3 * w) / 4, y + 6).lineTo(x + (3 * w) / 4, y + h - 4);
    }
    frame.stroke(line(0xfffbf6, 8, 1));
    frame
      .moveTo(x + 18, y + h - 16)
      .lineTo(x + w * 0.42, y + 26)
      .stroke(line(0xffffff, 5, 0.22));
    frame.roundRect(x - 26, y + h + 2, w + 52, 18, 8);
    paint(frame, 0xfffbf6, { outline: 0xd9cfe0, width: 2.4 });

    const curtains = new Graphics();
    this.drawCurtains(curtains);
    this.view.addChild(this.skyLayer, frame, curtains);
  }

  setHour(hour: number): void {
    if (Math.abs(hour - this.lastHour) < 0.05) return;
    this.lastHour = hour;
    const { x, y, w, h } = this.spec;
    const s = skyAt(hour);
    this.gradient?.destroy();
    this.gradient = new FillGradient({
      start: { x: 0, y: 0 },
      end: { x: 0, y: 1 },
      colorStops: [
        { offset: 0, color: s.top },
        { offset: 1, color: s.bottom },
      ],
    });
    this.sky
      .clear()
      .rect(x - 4, y - 4, w + 8, h + 8)
      .fill(this.gradient);
    this.stars.alpha = s.stars;
    this.sun.visible = s.sun !== null;
    if (s.sun) this.sun.position.set(x + w * (0.15 + s.sun.x * 0.7), y + 34 + (h * 0.55 - 34) * s.sun.y);
    this.moon.visible = s.moon !== null && s.darkness > 0.3;
    if (s.moon) this.moon.position.set(x + w * (0.2 + s.moon.x * 0.6), y + 40 + h * 0.4 * s.moon.y);
    // Le croissant de lune est découpé par un disque couleur du ciel.
    this.moon.clear().circle(0, 0, 20).fill(0xfff6d6);
    this.moon.circle(9, -5, 17).fill(s.top);
    this.cloud.tint = s.darkness > 0.5 ? mix(s.top, 0xd8ccf0, 0.4) : 0xffffff;
  }

  setParallax(dx: number): void {
    this.far.x = Math.max(-50, Math.min(50, dx));
  }

  update(t: number, reduced: boolean): void {
    const { x, y, w, h } = this.spec;
    const k = reduced ? 0.3 : (((t * 0.012) % 1) + 1) % 1;
    this.cloud.position.set(x - 50 + k * (w + 100), y + h * 0.32);
  }

  destroy(): void {
    this.gradient?.destroy();
    this.gradient = null;
    this.view.destroy({ children: true });
  }

  private glass(g: Graphics): Graphics {
    const { x, y, w, h, shape } = this.spec;
    if (shape === 'arch') {
      const r = w / 2;
      return g
        .moveTo(x, y + h)
        .lineTo(x, y + r)
        .arc(x + r, y + r, r, Math.PI, Math.PI * 2)
        .lineTo(x + w, y + h)
        .closePath();
    }
    return g.roundRect(x, y, w, h, shape === 'round' ? 48 : 14);
  }

  private drawCurtains(g: Graphics): void {
    const { x, y, w, h, curtain, curtainStyle } = this.spec;
    const o = outlineOf(curtain);
    const light = lighten(curtain, 0.35);
    const rodY = y - 18;
    if (curtainStyle === 'cafe') {
      const top = y + h * 0.56;
      g.moveTo(x - 10, top)
        .lineTo(x + w + 10, top)
        .stroke(line(0xe8cba8, 5, 1));
      const bottom = y + h + 4;
      g.moveTo(x - 6, top + 2)
        .lineTo(x + w + 6, top + 2)
        .lineTo(x + w + 6, bottom);
      const n = 8;
      for (let i = n; i > 0; i--) {
        const x0 = x - 6 + ((w + 12) * i) / n;
        const x1 = x - 6 + ((w + 12) * (i - 1)) / n;
        g.quadraticCurveTo((x0 + x1) / 2, bottom + 14, x1, bottom);
      }
      g.closePath();
      paint(g, light, { outline: o, width: 2.4 });
      for (let gx = x; gx < x + w; gx += 22) g.rect(gx, top + 4, 11, bottom - top - 6);
      g.fill({ color: curtain, alpha: 0.45 });
      return;
    }
    g.moveTo(x - 46, rodY)
      .lineTo(x + w + 46, rodY)
      .stroke(line(0xe8cba8, 6, 1));
    for (const fx of [x - 50, x + w + 50]) {
      g.circle(fx, rodY, 8);
      paint(g, 0xf3e2cf, { width: 2 });
    }
    for (const side of [-1, 1] as const) {
      const outer = side < 0 ? x - 40 : x + w + 40;
      const inner = side < 0 ? x + 24 : x + w - 24;
      const tie = y + h * 0.62;
      const bottom = y + h + (curtainStyle === 'tied' ? 26 : 10);
      g.moveTo(outer, rodY)
        .lineTo(inner, rodY)
        .quadraticCurveTo(inner - side * 6, tie - 60, outer + side * 8 + (inner - outer) * 0.25, tie)
        .quadraticCurveTo(outer + (inner - outer) * 0.45, bottom - 30, outer + (inner - outer) * 0.55, bottom)
        .lineTo(outer, bottom)
        .closePath();
      paint(g, curtain, { outline: o, width: 2.6 });
      for (const k of [0.3, 0.6]) {
        const fx = outer + (inner - outer) * k * 0.6;
        g.moveTo(fx, rodY + 10).quadraticCurveTo(fx + side * 4, tie - 20, fx, bottom - 10);
      }
      g.stroke(line(shade(curtain, 0.12), 2, 0.6));
      g.roundRect(outer + (inner - outer) * 0.22 - 12, tie - 7, 30, 14, 7);
      paint(g, 0xfffbf6, { outline: o, width: 2 });
    }
    if (curtainStyle === 'valance') {
      const n = 7;
      g.moveTo(x - 46, rodY - 6)
        .lineTo(x + w + 46, rodY - 6)
        .lineTo(x + w + 46, rodY + 30);
      for (let i = n; i > 0; i--) {
        const x0 = x - 46 + ((w + 92) * i) / n;
        const x1 = x - 46 + ((w + 92) * (i - 1)) / n;
        g.quadraticCurveTo((x0 + x1) / 2, rodY + 58, x1, rodY + 30);
      }
      g.closePath();
      paint(g, light, { outline: o, width: 2.6 });
    }
  }
}
