import { Container, FillGradient, Graphics } from 'pixi.js';
import { BLEED_BOTTOM, BLEED_SIDE, BLEED_TOP, FLOOR_Y, WORLD_W } from '../constants';
import { skyAt } from '../time/sky';
import { lighten, mix, shade } from '../util/color';
import { seeded } from '../util/math';
import { type Blob, blobs, cloudBlobs, flower, glow, heart, line, paint, softStar } from '../util/shapes';

const X0 = -BLEED_SIDE;
const X1 = WORLD_W + BLEED_SIDE;
const HORIZON = 600;
const GRASS = 0xbfe3b4;
const GRASS_DARK = 0xa9d69c;

interface Drifter {
  view: Graphics;
  speed: number;
  y: number;
  offset: number;
}

/** Décor extérieur du jardin ; seuls le ciel et les astres changent avec l'heure. */
export class GardenBackdrop {
  readonly back = new Container({ label: 'garden' });
  readonly glow = new Container({ label: 'garden-glow' });
  private readonly sky = new Graphics();
  private readonly skyTop = new Graphics();
  private readonly stars: Graphics[] = [];
  private readonly sun = new Graphics();
  private readonly moon = new Graphics();
  private readonly clouds: Drifter[] = [];
  private readonly swayers: { view: Container; phase: number; amp: number }[] = [];
  private readonly tree = new Container();
  private readonly butterflies: { view: Graphics; phase: number; cx: number; cy: number }[] = [];
  private readonly fireflies: { view: Graphics; phase: number; x: number; y: number }[] = [];
  private gradient: FillGradient | null = null;
  private lastHour = Number.NaN;
  private darkness = 0;

  constructor() {
    const rnd = seeded(7);
    this.back.addChild(this.skyTop, this.sky);
    for (let k = 0; k < 3; k++) {
      const g = new Graphics();
      for (let i = 0; i < 18; i++) {
        const x = X0 + rnd() * (X1 - X0);
        const y = 20 + rnd() * 360;
        if (i % 4 === 0) softStar(g, x, y, 4 + rnd() * 4).fill(0xfff6d6);
        else g.circle(x, y, 1.4 + rnd() * 1.6).fill(0xfff6d6);
      }
      this.stars.push(g);
      this.back.addChild(g);
    }
    this.sun.circle(0, 0, 92).fill({ color: 0xfff6d6, alpha: 0.25 });
    this.sun.circle(0, 0, 66).fill({ color: 0xfff1c2, alpha: 0.45 });
    this.sun
      .circle(0, 0, 44)
      .fill(0xffe9a8)
      .stroke(line(0xf6cf7a, 3, 0.9));
    this.back.addChild(this.sun, this.moon);

    for (const spec of [
      { y: 110, s: 1.2, speed: 6 },
      { y: 210, s: 0.8, speed: 9 },
      { y: 60, s: 0.7, speed: 4 },
      { y: 290, s: 1, speed: 7 },
      { y: 170, s: 0.6, speed: 11 },
    ]) {
      const g = new Graphics();
      blobs(g, cloudBlobs(0, 0, 200 * spec.s, 74 * spec.s), 0xffffff, null, 0);
      g.ellipse(0, 22 * spec.s, 80 * spec.s, 12 * spec.s).fill({ color: 0xd8ccf0, alpha: 0.35 });
      this.clouds.push({ view: g, speed: spec.speed, y: spec.y, offset: rnd() * (X1 - X0) });
      this.back.addChild(g);
    }

    const hills = new Graphics();
    hills.moveTo(X0, HORIZON).lineTo(X0, 500);
    hills.bezierCurveTo(200, 420, 420, 440, 640, 500).bezierCurveTo(860, 440, 1180, 410, 1400, 480).bezierCurveTo(1560, 450, 1700, 440, X1, 470);
    hills
      .lineTo(X1, HORIZON)
      .closePath()
      .fill(mix(GRASS, 0xd8ccf0, 0.45));
    hills.moveTo(X0, HORIZON).lineTo(X0, 540);
    hills.bezierCurveTo(300, 490, 520, 500, 760, 540).bezierCurveTo(1000, 500, 1300, 490, X1, 530);
    hills
      .lineTo(X1, HORIZON)
      .closePath()
      .fill(mix(GRASS, 0xc9e4f6, 0.3));
    for (const [x, y, r] of [
      [460, 470, 22],
      [520, 482, 16],
      [1020, 462, 20],
      [1480, 470, 18],
    ] as const) {
      hills.circle(x, y - r, r).fill(mix(GRASS_DARK, 0xd8ccf0, 0.35));
    }
    this.back.addChild(hills);

    this.buildTree();
    this.back.addChild(this.tree);

    const ground = new Graphics();
    ground.rect(X0, HORIZON, X1 - X0, BLEED_BOTTOM - HORIZON).fill(GRASS);
    for (let y = HORIZON + 40; y < 900; y += 80) ground.rect(X0, y, X1 - X0, 40).fill({ color: 0xffffff, alpha: 0.08 });
    for (let i = 0; i < 70; i++) {
      const x = X0 + rnd() * (X1 - X0);
      const y = HORIZON + 30 + rnd() * 300;
      ground
        .moveTo(x - 5, y)
        .lineTo(x - 2, y - 9)
        .moveTo(x + 1, y)
        .lineTo(x + 3, y - 11)
        .moveTo(x + 5, y)
        .lineTo(x + 8, y - 7);
    }
    ground.stroke(line(GRASS_DARK, 2.2, 0.9));
    for (let i = 0; i < 26; i++) {
      const x = X0 + rnd() * (X1 - X0);
      const y = HORIZON + 50 + rnd() * 280;
      if (Math.abs(y - FLOOR_Y) < 30 && x > 200 && x < 1500) continue;
      flower(ground, x, y, 6, i % 3 === 0 ? 0xfce4ec : 0xffffff, 0xffd77a, false);
    }
    const stones = [
      [70, 640, 34],
      [170, 680, 38],
      [290, 720, 40],
      [430, 752, 42],
      [580, 786, 44],
    ] as const;
    for (const [x, y, r] of stones) ground.ellipse(x, y, r, r * 0.38);
    ground.fill(0xf6eee2);
    for (const [x, y, r] of stones) ground.ellipse(x, y, r, r * 0.38);
    ground.stroke(line(0xd9c7ae, 2.2, 0.9));
    this.back.addChild(ground);

    this.back.addChild(this.buildFence(), this.buildHouse());

    for (let i = 0; i < 14; i++) {
      const fg = i >= 8;
      const x = fg ? 120 + (i - 8) * 260 + rnd() * 80 : 220 + i * 170 + rnd() * 60;
      const y = fg ? 880 + rnd() * 20 : HORIZON + 14 + rnd() * 6;
      const c = new Container();
      const g = new Graphics();
      const h = fg ? 34 + rnd() * 16 : 26 + rnd() * 14;
      for (const dx of [-8, -2, 4, 10]) g.moveTo(dx * 0.4, 0).quadraticCurveTo(dx, -h * 0.5, dx * 1.6, -h * (0.7 + rnd() * 0.3));
      g.stroke(line(i % 2 ? GRASS_DARK : shade(GRASS_DARK, 0.1), 3, 1));
      if (i % 3 !== 2) flower(g, 6, -h - 4, fg ? 9 : 7, [0xf8c9d8, 0xffffff, 0xd8ccf0, 0xffe9a8][i % 4] as number, 0xffd77a);
      c.addChild(g);
      c.position.set(x, y);
      this.swayers.push({ view: c, phase: rnd() * 6, amp: 0.06 + rnd() * 0.05 });
      this.back.addChild(c);
    }

    for (let i = 0; i < 2; i++) {
      const b = new Graphics();
      const c = i === 0 ? 0xf8c9d8 : 0xc9e4f6;
      for (const s of [-1, 1]) {
        b.ellipse(s * 8, -5, 8, 10)
          .fill(c)
          .stroke(line(shade(c, 0.3), 1.4));
        b.ellipse(s * 6, 7, 5, 6)
          .fill(lighten(c, 0.3))
          .stroke(line(shade(c, 0.3), 1.2));
      }
      b.roundRect(-1.6, -9, 3.2, 20, 1.6).fill(0x8a6f9e);
      this.butterflies.push({ view: b, phase: i * 2.3, cx: i === 0 ? 520 : 1080, cy: i === 0 ? 470 : 420 });
      this.back.addChild(b);
    }

    const doorLamp = new Graphics();
    glow(doorLamp, 136, 250, 120, 110, 0xffe2b8, 0.7, 9);
    this.glow.addChild(doorLamp);
    for (let i = 0; i < 9; i++) {
      const f = new Graphics();
      glow(f, 0, 0, 16, 16, 0xfff3b0, 0.8, 5);
      f.circle(0, 0, 3).fill(0xfffbe0);
      this.fireflies.push({ view: f, phase: rnd() * 10, x: 200 + rnd() * 1300, y: 480 + rnd() * 260 });
      this.glow.addChild(f);
    }
  }

  setHour(hour: number): void {
    if (Math.abs(hour - this.lastHour) < 0.05) return;
    this.lastHour = hour;
    const s = skyAt(hour);
    this.darkness = s.darkness;
    this.gradient?.destroy();
    this.gradient = new FillGradient({
      start: { x: 0, y: 0 },
      end: { x: 0, y: 1 },
      colorStops: [
        { offset: 0, color: s.top },
        { offset: 1, color: s.bottom },
      ],
    });
    this.skyTop
      .clear()
      .rect(X0, BLEED_TOP, X1 - X0, -BLEED_TOP + 2)
      .fill(s.top);
    this.sky
      .clear()
      .rect(X0, 0, X1 - X0, HORIZON + 20)
      .fill(this.gradient);
    for (const st of this.stars) st.alpha = s.stars;
    this.sun.visible = s.sun !== null;
    if (s.sun) this.sun.position.set(140 + s.sun.x * 1320, 100 + s.sun.y * 340);
    this.moon.visible = s.moon !== null && s.darkness > 0.25;
    if (s.moon) {
      this.moon.clear();
      glow(this.moon, 0, 0, 90, 90, 0xfff6d6, 0.35, 8);
      this.moon.circle(0, 0, 40).fill(0xfff6d6);
      this.moon.circle(18, -10, 35).fill(s.top);
      this.moon.circle(-20, 8, 4).fill({ color: 0xf1e3b8, alpha: 0.8 });
      this.moon.circle(-12, 22, 3).fill({ color: 0xf1e3b8, alpha: 0.8 });
      this.moon.position.set(180 + s.moon.x * 1240, 110 + s.moon.y * 300);
    }
    // Nuages opaques teintés vers le ciel : une transparence ferait apparaître les cercles qui se chevauchent.
    const cloudTint = s.darkness > 0.6 ? mix(s.top, 0xd8ccf0, 0.42) : s.darkness > 0.15 ? 0xf6d3e0 : 0xffffff;
    for (const c of this.clouds) c.view.tint = cloudTint;
  }

  get background(): number {
    return skyAt(Number.isNaN(this.lastHour) ? 14 : this.lastHour).top;
  }

  update(t: number, reduced: boolean): void {
    const span = X1 - X0 + 500;
    for (const c of this.clouds) {
      const x = reduced ? c.offset : (((c.offset + t * c.speed) % span) + span) % span;
      c.view.position.set(X0 - 250 + x, c.y);
    }
    for (const s of this.swayers) s.view.rotation = reduced ? 0 : Math.sin(t * 1.4 + s.phase) * s.amp;
    this.tree.rotation = reduced ? 0 : Math.sin(t * 0.6) * 0.008;
    const night = this.darkness > 0.6;
    for (const b of this.butterflies) {
      b.view.visible = !night;
      const k = reduced ? b.phase : t * 0.5 + b.phase;
      b.view.position.set(b.cx + Math.sin(k) * 140, b.cy + Math.sin(k * 2.1) * 40);
      b.view.scale.x = reduced ? 1 : 0.35 + 0.65 * Math.abs(Math.sin(t * 9 + b.phase));
    }
    for (const f of this.fireflies) {
      f.view.visible = night;
      const k = t * 0.4 + f.phase;
      f.view.position.set(f.x + (reduced ? 0 : Math.sin(k) * 40), f.y + (reduced ? 0 : Math.sin(k * 1.7) * 20));
      f.view.alpha = reduced ? 0.8 : 0.4 + 0.6 * Math.abs(Math.sin(k * 2.3));
    }
    this.stars.forEach((s, i) => {
      if (!reduced && this.darkness > 0.2) s.alpha = this.darkness * (0.7 + 0.3 * Math.sin(t * 1.5 + i * 2));
    });
  }

  destroy(): void {
    this.gradient?.destroy();
    this.gradient = null;
    this.back.destroy({ children: true });
    this.glow.destroy({ children: true });
  }

  private buildTree(): void {
    const g = new Graphics();
    const x = 1300;
    g.moveTo(x - 26, HORIZON + 6)
      .quadraticCurveTo(x - 14, 470, x - 22, 340)
      .lineTo(x + 18, 340)
      .quadraticCurveTo(x + 12, 470, x + 30, HORIZON + 6)
      .closePath();
    paint(g, 0xd2b49a, { width: 3 });
    g.moveTo(x - 4, 420)
      .quadraticCurveTo(x + 40, 380, x + 70, 360)
      .stroke(line(0xb89a80, 8, 1));
    const canopy: Blob[] = [
      { x: x - 110, y: 300, r: 78 },
      { x: x - 30, y: 230, r: 100 },
      { x: x + 80, y: 260, r: 88 },
      { x: x + 140, y: 330, r: 64 },
      { x: x - 140, y: 360, r: 56 },
      { x: x + 10, y: 340, r: 90 },
    ];
    blobs(g, canopy, 0xb5dca8, 0x86b97c, 3);
    for (const b of canopy.slice(0, 4)) g.ellipse(b.x - b.r * 0.3, b.y - b.r * 0.35, b.r * 0.35, b.r * 0.2).fill({ color: 0xffffff, alpha: 0.25 });
    const rnd = seeded(3);
    for (let i = 0; i < 22; i++) {
      const b = canopy[i % canopy.length] as Blob;
      const a = rnd() * Math.PI * 2;
      const d = rnd() * b.r * 0.75;
      flower(g, b.x + Math.cos(a) * d, b.y + Math.sin(a) * d, 7, i % 2 ? 0xfce4ec : 0xf8c9d8, 0xffe9a8, false);
    }
    heart(g, x + 60, 360, 22).fill(0xf4b6c2);
    this.tree.addChild(g);
    this.tree.pivot.set(x, HORIZON);
    this.tree.position.set(x, HORIZON);
  }

  private buildFence(): Graphics {
    const g = new Graphics();
    const c = 0xfffbf6;
    const o = 0xd9cfe0;
    g.roundRect(150, 548, X1 - 150, 12, 5)
      .roundRect(150, 584, X1 - 150, 12, 5)
      .fill(c)
      .stroke(line(o, 2.2));
    for (let x = 170; x < X1; x += 44) {
      g.moveTo(x, 616)
        .lineTo(x, 536)
        .quadraticCurveTo(x + 13, 512, x + 26, 536)
        .lineTo(x + 26, 616)
        .closePath();
    }
    g.fill(c);
    for (let x = 170; x < X1; x += 44) {
      g.moveTo(x, 616)
        .lineTo(x, 536)
        .quadraticCurveTo(x + 13, 512, x + 26, 536)
        .lineTo(x + 26, 616)
        .closePath();
    }
    g.stroke(line(o, 2.2, 1));
    return g;
  }

  private buildHouse(): Graphics {
    const g = new Graphics();
    const right = 168;
    g.rect(X0, BLEED_TOP, right - X0, HORIZON + 16 - BLEED_TOP).fill(0xfbf3e4);
    for (let y = 80; y < HORIZON; y += 34) g.moveTo(X0, y).lineTo(right, y);
    g.stroke(line(0xeadcc6, 2, 1));
    g.moveTo(right, BLEED_TOP)
      .lineTo(right, HORIZON + 16)
      .stroke(line(0xd9c7ae, 3, 1));
    // Avant-toit festonné.
    g.rect(X0, 20, right + 30 - X0, 40).fill(0xf4b6c2);
    for (let x = X0; x < right + 30; x += 34) g.circle(x + 17, 60, 17);
    g.fill(0xf4b6c2);
    g.moveTo(X0, 20)
      .lineTo(right + 30, 20)
      .stroke(line(0xd98fa4, 2.4));
    // Porte ouverte vers la cuisine, chaude et accueillante.
    const dx0 = -44;
    const dx1 = 110;
    const top = 300;
    const r = (dx1 - dx0) / 2;
    const arch = (gg: Graphics): Graphics =>
      gg
        .moveTo(dx0, HORIZON + 16)
        .lineTo(dx0, top + r)
        .arc(dx0 + r, top + r, r, Math.PI, Math.PI * 2)
        .lineTo(dx1, HORIZON + 16);
    arch(g).closePath().fill(0xfde7dc);
    g.rect(dx0, HORIZON - 20, dx1 - dx0, 36).fill(0xf7eedf);
    arch(g).stroke(line(0xf3e2cf, 18, 1));
    arch(g).stroke(line(0xd9c7ae, 2.4, 1));
    g.roundRect(dx0 - 20, HORIZON + 10, dx1 - dx0 + 40, 18, 6);
    paint(g, 0xece2d4, { width: 2.2 });
    // Petite lanterne à côté de la porte.
    g.roundRect(124, 226, 24, 34, 8);
    paint(g, 0xfff1c2, { outline: 0xd9c7ae, width: 2.2 });
    g.roundRect(120, 220, 32, 8, 4).fill(0xb9a5c9);
    // Jardinière sous une fenêtre ronde.
    g.circle(30, 160, 38);
    paint(g, 0xc9e4f6, { outline: 0xd9cfe0, width: 2.4 });
    g.circle(30, 160, 38).stroke(line(0xfffbf6, 10, 1));
    g.roundRect(-20, 202, 100, 22, 8);
    paint(g, 0xe8cba8, { width: 2.2 });
    for (let i = 0; i < 4; i++) flower(g, -6 + i * 24, 198, 9, [0xf8c9d8, 0xffe9a8, 0xd8ccf0, 0xffffff][i] as number, 0xffd77a);
    return g;
  }
}
