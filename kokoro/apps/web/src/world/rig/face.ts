import type { Expression } from '@kokoro/shared';
import { Container, Graphics } from 'pixi.js';
import { clamp, osc } from '../util/math';
import { drop, line, sparkle } from '../util/shapes';
import type { RigPalette } from './palette';
import type { Pose } from './types';

type EyeStyle = 'open' | 'wide' | 'sparkly' | 'teary' | 'down' | 'halfLid' | 'flatLid' | 'angry' | 'happyArc' | 'closedArc' | 'sleepU';
type BrowStyle = 'soft' | 'raised' | 'high' | 'worried' | 'angry' | 'relaxed' | 'flat' | 'asym' | 'asymHigh';
type MouthStyle = 'smile' | 'openSmile' | 'bigOpen' | 'frown' | 'pout' | 'o' | 'smallO' | 'side' | 'yawn' | 'sleepO' | 'wavy' | 'cat' | 'flat';
type FaceFx = 'tear' | 'anger' | 'sparkles' | 'question' | 'shyLines' | 'shock' | 'noseBubble' | 'sigh';

interface FaceSpec {
  eyes: EyeStyle;
  brows: BrowStyle;
  mouth: MouthStyle;
  blush: number;
  fx: FaceFx[];
  look?: { x: number; y: number };
  /** Joues qui remontent sous les yeux (sourire des yeux). */
  smilingEyes?: boolean;
}

/** Table déclarative des expressions : ajouter une expression = ajouter une ligne. */
export const FACE_SPECS: Record<Expression, FaceSpec> = {
  neutral: { eyes: 'open', brows: 'soft', mouth: 'smile', blush: 0.45, fx: [] },
  happy: { eyes: 'open', brows: 'raised', mouth: 'openSmile', blush: 0.65, fx: [], smilingEyes: true },
  joyful: { eyes: 'happyArc', brows: 'raised', mouth: 'bigOpen', blush: 0.9, fx: ['sparkles'] },
  sad: { eyes: 'teary', brows: 'worried', mouth: 'frown', blush: 0.3, fx: ['tear'] },
  angry: { eyes: 'angry', brows: 'angry', mouth: 'pout', blush: 0.6, fx: ['anger'] },
  surprised: { eyes: 'wide', brows: 'high', mouth: 'o', blush: 0.4, fx: ['shock'] },
  thinking: { eyes: 'open', brows: 'asym', mouth: 'side', blush: 0.35, fx: [], look: { x: 3.5, y: -3.5 } },
  sleepy: { eyes: 'halfLid', brows: 'relaxed', mouth: 'yawn', blush: 0.45, fx: [] },
  asleep: { eyes: 'sleepU', brows: 'relaxed', mouth: 'sleepO', blush: 0.55, fx: ['noseBubble'] },
  shy: { eyes: 'down', brows: 'worried', mouth: 'wavy', blush: 1, fx: ['shyLines'], look: { x: -2.5, y: 3 } },
  curious: { eyes: 'sparkly', brows: 'asymHigh', mouth: 'smallO', blush: 0.45, fx: ['question'] },
  content: { eyes: 'closedArc', brows: 'soft', mouth: 'cat', blush: 0.75, fx: [] },
  bored: { eyes: 'flatLid', brows: 'flat', mouth: 'flat', blush: 0.25, fx: ['sigh'], look: { x: 3, y: 1 } },
};

const EYE_X = 30;
const EYE_Y = 14;
const MOUTH_Y = 44;
const BLINKABLE: ReadonlySet<EyeStyle> = new Set(['open', 'wide', 'sparkly', 'teary', 'down', 'halfLid', 'flatLid', 'angry']);

interface Eye {
  root: Container;
  open: Container;
  iris: Container;
  closed: Graphics;
}

/**
 * Visage du rig. Les formes ne sont reconstruites qu'au changement d'expression
 * ou d'apparence ; clignement, bouche parlante et effets n'utilisent que des transformations.
 */
export class FaceView {
  /** Sous la frange : joues, yeux, bouche. */
  readonly under = new Container();
  /** Au-dessus de la frange : sourcils et effets. */
  readonly over = new Container();

  private eyes: Eye[] = [];
  private mouthBase = new Graphics();
  private mouthOpen = new Graphics();
  private spec: FaceSpec = FACE_SPECS.neutral;
  private animators: ((t: number, reduced: boolean) => void)[] = [];
  private nextBlink = 2.5;
  private blinkUntil = -1;

  build(expression: Expression, p: RigPalette): void {
    this.spec = FACE_SPECS[expression] ?? FACE_SPECS.neutral;
    for (const c of [...this.under.removeChildren(), ...this.over.removeChildren()]) c.destroy({ children: true });
    this.animators = [];
    this.eyes = [];

    const spec = this.spec;
    this.under.addChild(this.drawBlush(spec, p));
    for (const side of [-1, 1] as const) this.eyes.push(this.buildEye(side, spec, p));
    if (spec.smilingEyes) {
      const cheeks = new Graphics();
      for (const side of [-1, 1]) cheeks.ellipse(side * EYE_X, EYE_Y + 21, 16, 7.5).fill(p.skin);
      this.under.addChild(cheeks);
    }

    this.mouthBase = new Graphics();
    drawMouth(this.mouthBase, spec.mouth, p);
    this.mouthOpen = new Graphics();
    this.mouthOpen
      .ellipse(0, 0, 7.5, 8)
      .fill(p.mouthInside)
      .stroke(line(p.mouth, 2.4, 0.95))
      .ellipse(0, 4.2, 4.6, 2.8)
      .fill(p.tongue);
    this.mouthOpen.position.set(0, MOUTH_Y + 3);
    this.mouthOpen.visible = false;
    this.under.addChild(this.mouthBase, this.mouthOpen);

    const brows = new Graphics();
    drawBrows(brows, spec.brows, p);
    this.over.addChild(brows);
    for (const fx of spec.fx) this.buildFx(fx);
  }

  update(t: number, pose: Pose, reduced: boolean): void {
    const spec = this.spec;
    const forcedClosed = pose.eyes === 'closed';
    if (t >= this.nextBlink) {
      this.blinkUntil = t + 0.14;
      // Intervalle irrégulier mais borné : un clignement toutes les 2,4 à 5 s.
      this.nextBlink = t + 2.4 + ((((Math.sin(t * 12.9898) * 43758.5453) % 1) + 1) % 1) * 2.6;
    }
    const blinking = t < this.blinkUntil && BLINKABLE.has(spec.eyes);
    const lookX = clamp((spec.look?.x ?? 0) + pose.lookX, -4.5, 4.5);
    const lookY = clamp((spec.look?.y ?? 0) + pose.lookY, -4.5, 4.5);
    for (const eye of this.eyes) {
      const closed = forcedClosed || blinking;
      eye.open.visible = !closed && BLINKABLE.has(spec.eyes);
      eye.closed.visible = closed || !BLINKABLE.has(spec.eyes);
      eye.iris.position.set(lookX, lookY);
    }

    const mouthMode = pose.mouth;
    if (mouthMode === 'auto') {
      this.mouthBase.visible = true;
      this.mouthOpen.visible = false;
    } else {
      this.mouthBase.visible = false;
      this.mouthOpen.visible = true;
      if (mouthMode === 'talk') {
        const k = reduced ? 0.6 : 0.35 + 0.65 * Math.abs(Math.sin(t * 11.5) * Math.cos(t * 4.3));
        this.mouthOpen.scale.set(1, k);
      } else if (mouthMode === 'chew') {
        this.mouthOpen.scale.set(0.7 + 0.15 * Math.sin(t * 9), 0.32 + 0.18 * Math.abs(Math.sin(t * 9)));
      } else {
        this.mouthOpen.scale.set(1.05, 1.25);
      }
    }
    for (const animate of this.animators) animate(t, reduced);
  }

  private drawBlush(spec: FaceSpec, p: RigPalette): Graphics {
    const g = new Graphics();
    const a = spec.blush;
    const big = spec.fx.includes('shyLines') ? 1.3 : 1;
    for (const side of [-1, 1]) {
      const x = side * 49;
      g.ellipse(x, EYE_Y + 22, 15 * big, 8.5 * big).fill({ color: p.blush, alpha: 0.22 * a });
      g.ellipse(x, EYE_Y + 22, 11 * big, 6 * big).fill({ color: p.blush, alpha: 0.42 * a });
    }
    return g;
  }

  private buildEye(side: -1 | 1, spec: FaceSpec, p: RigPalette): Eye {
    const root = new Container();
    root.position.set(side * EYE_X, EYE_Y);
    const open = new Container();
    const iris = new Container();
    const style = spec.eyes;
    const wide = style === 'wide';

    const white = new Graphics().ellipse(0, 0, wide ? 13.5 : 12.5, wide ? 18 : 16.5).fill(0xffffff);
    open.addChild(white);

    const ig = new Graphics();
    const irx = wide ? 8.5 : 11.5;
    const iry = wide ? 11 : 15;
    ig.ellipse(0, 1.5, irx, iry).fill(p.eye);
    ig.ellipse(0, 1.5 - iry * 0.36, irx * 0.88, iry * 0.58).fill({ color: p.eyeDark, alpha: 0.42 });
    ig.ellipse(0, 1.5 + iry * 0.55, irx * 0.62, iry * 0.32).fill({ color: p.eyeLight, alpha: 0.85 });
    ig.ellipse(0, 2, wide ? 3.4 : 5.2, wide ? 4.6 : 7).fill(p.eyeDark);
    // Reflets toujours du même côté (lumière en haut à gauche), y compris pour l'œil miroir.
    ig.circle(wide ? -3 : -4.2, wide ? -4 : -5.5, wide ? 3.2 : 4.4).fill(0xffffff);
    if (style === 'sparkly') {
      sparkle(ig, 3.5, 4.5, 5, 0.2).fill(0xffffff);
    } else {
      ig.circle(4, 7.5, wide ? 1.5 : 2).fill(0xffffff);
    }
    if (style === 'teary') {
      ig.ellipse(0, 10, irx * 0.9, 3.2).fill({ color: 0xffffff, alpha: 0.45 });
      ig.circle(-6, 7, 1.6).fill(0xffffff);
    }
    if (style === 'down') iris.position.set(0, 3);
    iris.addChild(ig);
    open.addChild(iris);

    const lid = new Graphics();
    const s = side;
    const L = p.lash;
    if (style === 'halfLid' || style === 'flatLid' || style === 'angry' || style === 'down') {
      const inner = style === 'angry' ? -3 : style === 'halfLid' ? 0 : style === 'down' ? -9 : -3;
      const outer = style === 'angry' ? -14 : style === 'halfLid' ? 0 : style === 'down' ? -8 : -3;
      const ctrl = style === 'halfLid' ? -4 : style === 'down' ? -15 : style === 'angry' ? -10 : -3.5;
      lid
        .moveTo(-s * 15, inner)
        .quadraticCurveTo(0, ctrl, s * 15, outer)
        .lineTo(s * 16, -26)
        .lineTo(-s * 16, -26)
        .closePath()
        .fill(p.skin);
      lid
        .moveTo(-s * 13.5, inner)
        .quadraticCurveTo(0, ctrl, s * 13.5, outer)
        .stroke(line(L, 3.6, 1));
      lid
        .moveTo(s * 13, outer)
        .lineTo(s * 17, outer - 3)
        .stroke(line(L, 2.4, 1));
    } else {
      const top = wide ? -19 : style === 'teary' ? -18 : -21;
      const outerY = style === 'teary' ? -7 : wide ? -12 : -10;
      lid
        .moveTo(-s * 12, -9 + (wide ? -2 : 0))
        .quadraticCurveTo(-s * 2, top, s * 13, outerY)
        .stroke(line(L, 3.6, 1));
      lid
        .moveTo(s * 12, outerY)
        .lineTo(s * 17, outerY - 4)
        .stroke(line(L, 2.6, 1));
    }
    lid
      .moveTo(s * 7, wide ? 17 : 15.5)
      .quadraticCurveTo(s * 10, 14, s * 11.5, 10)
      .stroke(line(L, 1.6, 0.45));
    open.addChild(lid);

    const closed = new Graphics();
    drawClosedEye(closed, BLINKABLE.has(style) ? 'sleepU' : style, s, L);

    root.addChild(open, closed);
    this.under.addChild(root);
    return { root, open, iris, closed };
  }

  private buildFx(fx: FaceFx): void {
    switch (fx) {
      case 'tear': {
        const streak = new Graphics()
          .moveTo(EYE_X + 9, EYE_Y + 14)
          .quadraticCurveTo(EYE_X + 13, EYE_Y + 22, EYE_X + 12, EYE_Y + 30)
          .stroke(line(0x9fd3ee, 3, 0.55));
        const tear = new Graphics();
        drop(tear, 0, 0, 8)
          .fill(0xc6e8f8)
          .stroke(line(0x7fb8d6, 1.8, 0.9));
        tear.ellipse(-1.8, 1.5, 1.6, 2.4).fill({ color: 0xffffff, alpha: 0.9 });
        this.over.addChild(streak, tear);
        this.animators.push((t, reduced) => {
          const k = reduced ? 0.3 : (t % 1.8) / 1.8;
          tear.position.set(EYE_X + 12, EYE_Y + 24 + k * 22);
          tear.alpha = reduced ? 1 : k < 0.8 ? 1 : 1 - (k - 0.8) / 0.2;
        });
        break;
      }
      case 'anger': {
        const mark = new Graphics();
        const c = 0xef6f92;
        for (let i = 0; i < 4; i++) {
          const a = (i * Math.PI) / 2 + Math.PI / 4;
          const p0 = { x: Math.cos(a - 0.62) * 4.5, y: Math.sin(a - 0.62) * 4.5 };
          const p1 = { x: Math.cos(a) * 14, y: Math.sin(a) * 14 };
          const p2 = { x: Math.cos(a + 0.62) * 4.5, y: Math.sin(a + 0.62) * 4.5 };
          mark.moveTo(p0.x, p0.y).quadraticCurveTo(p1.x, p1.y, p2.x, p2.y);
        }
        mark.stroke(line(c, 4.6, 1));
        mark.position.set(60, -34);
        this.over.addChild(mark);
        this.animators.push((t, reduced) => mark.scale.set(reduced ? 1 : 1 + 0.12 * Math.max(0, osc(t, 0.7))));
        break;
      }
      case 'sparkles': {
        const spots = [
          { x: -98, y: -34, r: 10, ph: 0 },
          { x: 94, y: -52, r: 12, ph: 0.33 },
          { x: 104, y: 4, r: 7, ph: 0.66 },
        ];
        for (const s of spots) {
          const g = new Graphics();
          sparkle(g, 0, 0, s.r)
            .fill(0xffe9a8)
            .stroke(line(0xf2c46b, 1.6, 0.8));
          sparkle(g, 0, 0, s.r * 0.45).fill(0xffffff);
          g.position.set(s.x, s.y);
          this.over.addChild(g);
          this.animators.push((t, reduced) => {
            const k = reduced ? 0.9 : 0.55 + 0.45 * Math.max(0, osc(t, 1.1, s.ph));
            g.scale.set(k);
            g.rotation = reduced ? 0 : osc(t, 3, s.ph) * 0.2;
          });
        }
        break;
      }
      case 'question': {
        const q = new Graphics();
        q.moveTo(-8, -7)
          .quadraticCurveTo(-7, -18, 1, -18)
          .quadraticCurveTo(10, -17, 9, -8)
          .quadraticCurveTo(8, -2, 1, 1)
          .lineTo(1, 6)
          .stroke(line(0x9b86d6, 5.5, 1));
        q.circle(1, 14, 3.4).fill(0x9b86d6);
        q.position.set(104, -70);
        q.rotation = 0.18;
        this.over.addChild(q);
        this.animators.push((t, reduced) => {
          q.y = -70 + (reduced ? 0 : osc(t, 1.6) * 4);
        });
        break;
      }
      case 'shyLines': {
        const g = new Graphics();
        for (const side of [-1, 1]) {
          const x = side * 49;
          for (let i = 0; i < 3; i++) g.moveTo(x - 9 + i * 7, EYE_Y + 28).lineTo(x - 4 + i * 7, EYE_Y + 17);
        }
        g.stroke(line(0xe46f96, 2.2, 0.75));
        this.under.addChild(g);
        break;
      }
      case 'shock': {
        const g = new Graphics();
        for (const side of [-1, 1]) {
          for (let i = 0; i < 3; i++) {
            const a = -0.5 - i * 0.42;
            const r0 = 86;
            const cx = side * 6;
            const cy = -38;
            g.moveTo(cx + side * Math.cos(a) * r0, cy + Math.sin(a) * r0).lineTo(cx + side * Math.cos(a) * (r0 + 15), cy + Math.sin(a) * (r0 + 15));
          }
        }
        g.stroke(line(0x9b86d6, 3.2, 0.85));
        this.over.addChild(g);
        this.animators.push((t, reduced) => {
          g.alpha = reduced ? 1 : 0.6 + 0.4 * Math.max(0, osc(t, 0.5));
        });
        break;
      }
      case 'noseBubble': {
        const b = new Graphics();
        b.circle(0, 0, 10)
          .fill({ color: 0xd7eefa, alpha: 0.55 })
          .stroke(line(0x9fcfe6, 1.8, 0.85));
        b.ellipse(-3.5, -3.5, 2.6, 1.8).fill({ color: 0xffffff, alpha: 0.95 });
        this.under.addChild(b);
        this.animators.push((t, reduced) => {
          const k = reduced ? 0.8 : 0.45 + 0.55 * (0.5 + 0.5 * osc(t, 3.2));
          b.scale.set(k);
          b.position.set(15 + 10 * k, EYE_Y + 18 + 4 * k);
        });
        break;
      }
      case 'sigh': {
        const puff = new Graphics();
        for (const c of [
          { x: 0, y: 0, r: 6 },
          { x: 7, y: -3, r: 7 },
          { x: 13, y: 2, r: 5.5 },
        ]) {
          puff.circle(c.x, c.y, c.r);
        }
        puff.fill({ color: 0xeef0f8, alpha: 0.95 }).stroke(line(0xb9b4d6, 1.6, 0.8));
        this.over.addChild(puff);
        this.animators.push((t, reduced) => {
          const k = reduced ? 0.4 : (t % 2.6) / 2.6;
          puff.position.set(22 + k * 26, MOUTH_Y + 2 - k * 12);
          puff.alpha = reduced ? 0.9 : k < 0.7 ? 1 : 1 - (k - 0.7) / 0.3;
          puff.scale.set(0.7 + k * 0.5);
        });
        break;
      }
    }
  }
}

function drawClosedEye(g: Graphics, style: EyeStyle, s: -1 | 1, color: number): void {
  switch (style) {
    case 'happyArc':
      g.moveTo(-12, 5)
        .quadraticCurveTo(0, -14, 12, 5)
        .stroke(line(color, 3.8, 1));
      g.moveTo(s * 11, 3)
        .lineTo(s * 16, 0)
        .stroke(line(color, 2.4, 1));
      break;
    case 'closedArc':
      g.moveTo(-12, 4)
        .quadraticCurveTo(0, -8, 12, 4)
        .stroke(line(color, 3.6, 1));
      g.moveTo(s * 11.5, 3)
        .lineTo(s * 16, 1)
        .stroke(line(color, 2.2, 1));
      break;
    default:
      g.moveTo(-12, 1)
        .quadraticCurveTo(0, 11, 12, 1)
        .stroke(line(color, 3.6, 1));
      g.moveTo(s * 11, 2)
        .lineTo(s * 16, 0)
        .stroke(line(color, 2.2, 1));
      for (const k of [-0.45, 0.05, 0.5]) {
        const x = k * 12;
        const y = 1 + 10 * (1 - k * k) * 0.5;
        g.moveTo(x, y + 1).lineTo(x + s * 1.2, y + 5);
      }
      g.stroke(line(color, 1.8, 0.85));
      break;
  }
}

function drawBrows(g: Graphics, style: BrowStyle, p: RigPalette): void {
  for (const s of [-1, 1] as const) {
    const xi = s * 17;
    const xm = s * 30;
    const xo = s * 42;
    switch (style) {
      case 'soft':
        g.moveTo(xi, -12).quadraticCurveTo(xm, -18, xo, -13);
        break;
      case 'raised':
        g.moveTo(xi, -17).quadraticCurveTo(xm, -24, xo, -18);
        break;
      case 'high':
        g.moveTo(xi, -21).quadraticCurveTo(xm, -31, xo, -22);
        break;
      case 'worried':
        g.moveTo(xi, -20).quadraticCurveTo(xm, -16, xo, -10);
        break;
      case 'angry':
        g.moveTo(xi, -7).quadraticCurveTo(xm, -12, xo, -20);
        break;
      case 'relaxed':
        g.moveTo(xi, -10).quadraticCurveTo(xm, -13, xo, -10);
        break;
      case 'flat':
        g.moveTo(xi, -12).lineTo(xo, -12.5);
        break;
      case 'asym':
        if (s === 1) g.moveTo(xi, -19).quadraticCurveTo(xm, -27, xo, -20);
        else g.moveTo(xi, -10).quadraticCurveTo(xm, -13, xo, -11);
        break;
      case 'asymHigh':
        if (s === 1) g.moveTo(xi, -21).quadraticCurveTo(xm, -30, xo, -22);
        else g.moveTo(xi, -15).quadraticCurveTo(xm, -21, xo, -16);
        break;
    }
  }
  g.stroke(line(p.brow, style === 'angry' ? 4.4 : 3.6, 0.95));
}

function drawMouth(g: Graphics, style: MouthStyle, p: RigPalette): void {
  const y = MOUTH_Y;
  const ln = line(p.mouth, 2.8, 0.95);
  switch (style) {
    case 'smile':
      g.moveTo(-7, y - 2)
        .quadraticCurveTo(0, y + 5, 7, y - 2)
        .stroke(ln);
      break;
    case 'openSmile':
      g.moveTo(-10, y - 4)
        .quadraticCurveTo(0, y - 2, 10, y - 4)
        .quadraticCurveTo(9, y + 10, 0, y + 10)
        .quadraticCurveTo(-9, y + 10, -10, y - 4)
        .closePath()
        .fill(p.mouthInside)
        .stroke(line(p.mouth, 2.4, 0.95));
      g.ellipse(0, y + 6.5, 5.2, 3).fill(p.tongue);
      break;
    case 'bigOpen':
      g.moveTo(-14, y - 5)
        .quadraticCurveTo(0, y - 2, 14, y - 5)
        .quadraticCurveTo(13, y + 14, 0, y + 14)
        .quadraticCurveTo(-13, y + 14, -14, y - 5)
        .closePath()
        .fill(p.mouthInside)
        .stroke(line(p.mouth, 2.4, 0.95));
      g.ellipse(0, y + 9, 7.5, 4.2).fill(p.tongue);
      break;
    case 'frown':
      g.moveTo(-7, y + 3)
        .quadraticCurveTo(0, y - 4, 7, y + 3)
        .stroke(ln);
      break;
    case 'pout':
      g.moveTo(-9, y + 4)
        .quadraticCurveTo(0, y - 7, 9, y + 4)
        .quadraticCurveTo(0, y + 1, -9, y + 4)
        .closePath()
        .fill(p.mouthInside)
        .stroke(line(p.mouth, 2.4, 0.95));
      break;
    case 'o':
      g.ellipse(0, y + 2, 5.5, 7)
        .fill(p.mouthInside)
        .stroke(line(p.mouth, 2.4, 0.95));
      break;
    case 'smallO':
      g.ellipse(0, y + 1, 3.8, 4.4)
        .fill(p.mouthInside)
        .stroke(line(p.mouth, 2.2, 0.95));
      break;
    case 'side':
      g.moveTo(2, y)
        .quadraticCurveTo(7, y - 3, 12, y + 0.5)
        .stroke(ln);
      break;
    case 'yawn':
      g.ellipse(0, y + 3, 5, 6.5)
        .fill(p.mouthInside)
        .stroke(line(p.mouth, 2.2, 0.95));
      break;
    case 'sleepO':
      g.ellipse(0, y + 1, 3, 3.4)
        .fill(p.mouthInside)
        .stroke(line(p.mouth, 2, 0.9));
      break;
    case 'wavy':
      g.moveTo(-9, y + 1)
        .quadraticCurveTo(-4.5, y - 4, 0, y + 1)
        .quadraticCurveTo(4.5, y + 6, 9, y + 1)
        .stroke(ln);
      break;
    case 'cat':
      g.moveTo(-9, y - 2)
        .quadraticCurveTo(-4.5, y + 5, 0, y - 1)
        .quadraticCurveTo(4.5, y + 5, 9, y - 2)
        .stroke(ln);
      break;
    case 'flat':
      g.moveTo(-6, y + 1)
        .lineTo(7, y)
        .stroke(ln);
      break;
  }
}
