import { Container, Graphics } from 'pixi.js';
import type { EffectKey } from '../rig/types';
import { clamp, easeOutBack, osc } from '../util/math';
import { blobs, cloudBlobs, heart, line, musicNote, sparkle, zLetter } from '../util/shapes';

interface Effect {
  view: Container;
  /** Ancré au sommet de la tête (true) ou aux pieds (false). */
  head: boolean;
  update(t: number, reduced: boolean, facing: 1 | -1): void;
}

const LAV = 0x9b86d6;

/** Cycle 0..1 décalé, pour les éléments qui montent puis disparaissent. */
const cycle = (t: number, period: number, offset: number): number => (((t / period + offset) % 1) + 1) % 1;
const fade = (k: number, inEnd = 0.15, outStart = 0.7): number => (k < inEnd ? k / inEnd : k > outStart ? 1 - (k - outStart) / (1 - outStart) : 1);

function zzz(): Effect {
  const view = new Container();
  const letters = [0, 1, 2].map((i) => {
    const g = new Graphics();
    // Liseré blanc : même lettre, trait plus épais, pour rester lisible sur tous les fonds.
    zLetter(g, 0, 0, 22, 0xffffff, 5);
    const inner = new Graphics();
    zLetter(inner, 0, 0, 22, LAV);
    const c = new Container();
    c.addChild(g, inner);
    view.addChild(c);
    return { c, i };
  });
  return {
    view,
    head: true,
    update(t, reduced) {
      for (const { c, i } of letters) {
        if (reduced) {
          c.position.set(30 + i * 26, -10 - i * 30);
          c.scale.set(0.6 + i * 0.22);
          c.alpha = 0.9;
          continue;
        }
        const k = cycle(t, 3.3, i / 3);
        c.position.set(26 + k * 56 + Math.sin(k * 6) * 6, -6 - k * 92);
        c.scale.set(0.55 + k * 0.6);
        c.alpha = fade(k);
      }
    },
  };
}

function sparkles(): Effect {
  const view = new Container();
  const spots = [
    { x: -118, y: 40, r: 13, c: 0xffe9a8, ph: 0 },
    { x: 112, y: 16, r: 16, c: 0xffffff, ph: 0.25 },
    { x: -86, y: -40, r: 10, c: 0xf8c9d8, ph: 0.5 },
    { x: 92, y: 100, r: 11, c: 0xffe9a8, ph: 0.75 },
    { x: 18, y: -46, r: 9, c: 0xc9e4f6, ph: 0.4 },
  ];
  const items = spots.map((s) => {
    const g = new Graphics();
    sparkle(g, 0, 0, s.r)
      .fill(s.c)
      .stroke(line(0xe8b85c, 1.6, 0.6));
    sparkle(g, 0, 0, s.r * 0.4).fill(0xffffff);
    g.position.set(s.x, s.y);
    view.addChild(g);
    return { g, s };
  });
  return {
    view,
    head: true,
    update(t, reduced) {
      for (const { g, s } of items) {
        const k = reduced ? 0.85 : 0.35 + 0.65 * Math.max(0, osc(t, 0.9, s.ph));
        g.scale.set(k);
        g.rotation = reduced ? 0 : t * 0.8 + s.ph;
      }
    },
  };
}

function exclaim(): Effect {
  const view = new Container();
  const g = new Graphics();
  g.circle(0, 0, 25).fill(0xffffff).stroke(line(0xef8fb0, 3));
  g.roundRect(-4.5, -16, 9, 21, 4.5).fill(0xef6f92);
  g.circle(0, 11, 4.6).fill(0xef6f92);
  for (const a of [-0.5, 0, 0.5]) {
    const x = Math.sin(a) * 34;
    const y = -Math.cos(a) * 34;
    g.moveTo(x, y).lineTo(x * 1.3, y * 1.3);
  }
  g.stroke(line(0xef8fb0, 3.2));
  g.position.set(72, -18);
  view.addChild(g);
  return {
    view,
    head: true,
    update(t, reduced) {
      const k = reduced ? 1 : clamp(easeOutBack((t % 2.8) / 0.3), 0, 1.2);
      g.scale.set(k);
      g.rotation = reduced ? 0.12 : 0.12 + 0.06 * Math.sin(t * 7);
    },
  };
}

function thinkBubble(): Effect {
  const view = new Container();
  const g = new Graphics();
  blobs(g, cloudBlobs(0, 0, 96, 50), 0xffffff, 0xc9bce8, 3);
  for (const [x, y, r] of [
    [-50, 44, 8],
    [-66, 64, 5],
  ] as const) {
    g.circle(x, y, r).fill(0xffffff).stroke(line(0xc9bce8, 2.6));
  }
  const dots = [-22, 0, 22].map((x) => {
    const d = new Graphics().circle(0, 0, 5.5).fill(LAV);
    d.position.set(x, 4);
    return d;
  });
  const bubble = new Container();
  bubble.addChild(g, ...dots);
  bubble.position.set(96, -40);
  view.addChild(bubble);
  return {
    view,
    head: true,
    update(t, reduced) {
      dots.forEach((d, i) => {
        const k = reduced ? 1 : 0.35 + 0.65 * Math.max(0, Math.sin(t * 4 - i * 0.9));
        d.alpha = k;
        d.y = 4 - (reduced ? 0 : k * 3);
      });
      bubble.y = -40 + (reduced ? 0 : osc(t, 2.4) * 3);
    },
  };
}

function notes(): Effect {
  const view = new Container();
  const colors = [0xef8fb0, LAV, 0x7fbfe0];
  const items = colors.map((c, i) => {
    const g = new Graphics();
    musicNote(g, 0, 0, 30, 0xffffff);
    const inner = new Graphics();
    musicNote(inner, 0, 0, 26, c);
    const holder = new Container();
    // Silhouette blanche légèrement plus grande : lisible sur tous les fonds.
    g.position.set(-1, 1);
    holder.addChild(g, inner);
    view.addChild(holder);
    return { holder, i };
  });
  return {
    view,
    head: true,
    update(t, reduced) {
      for (const { holder, i } of items) {
        if (reduced) {
          holder.position.set(64 + i * 30, -6 - i * 28);
          holder.alpha = 0.95;
          continue;
        }
        const k = cycle(t, 2.8, i / 3);
        const side = i % 2 === 0 ? 1 : -1;
        holder.position.set(side * (70 + k * 26) + Math.sin(k * 7) * 8, 40 - k * 120);
        holder.rotation = Math.sin(k * 5) * 0.25;
        holder.alpha = fade(k);
      }
    },
  };
}

function steam(): Effect {
  const view = new Container();
  const puffs = [-1, 1].map((side) => {
    const g = new Graphics();
    blobs(g, cloudBlobs(0, 0, 40, 22), 0xfff4f6, 0xf2a7bd, 2.4);
    view.addChild(g);
    return { g, side };
  });
  return {
    view,
    head: true,
    update(t, reduced) {
      for (const { g, side } of puffs) {
        const k = reduced ? 0.4 : cycle(t, 1.1, side > 0 ? 0.5 : 0);
        g.position.set(side * (52 + k * 30), 16 - k * 40);
        g.scale.set(0.6 + k * 0.6);
        g.alpha = reduced ? 0.9 : fade(k, 0.1, 0.6);
      }
    },
  };
}

function gloom(): Effect {
  const view = new Container();
  const g = new Graphics();
  for (const x of [-34, -8, 18, 44]) {
    g.moveTo(x, -6)
      .quadraticCurveTo(x + 6, 6, x, 18)
      .quadraticCurveTo(x - 6, 30, x, 42);
  }
  g.stroke(line(0x9aa6d8, 3.2, 0.75));
  g.position.set(-6, 0);
  view.addChild(g);
  return {
    view,
    head: true,
    update(t, reduced) {
      g.alpha = reduced ? 0.7 : 0.45 + 0.35 * (0.5 + 0.5 * osc(t, 2.6));
    },
  };
}

function hearts(): Effect {
  const view = new Container();
  const items = [0, 1, 2].map((i) => {
    const g = new Graphics();
    heart(g, 0, 0, 22)
      .fill(i === 1 ? 0xf8c9d8 : 0xf4a6ba)
      .stroke(line(0xffffff, 2.4, 0.95));
    view.addChild(g);
    return { g, i };
  });
  return {
    view,
    head: true,
    update(t, reduced) {
      for (const { g, i } of items) {
        if (reduced) {
          g.position.set(-70 + i * 70, -10 - (i % 2) * 22);
          g.alpha = 0.95;
          continue;
        }
        const k = cycle(t, 2.4, i / 3);
        g.position.set(-80 + i * 80 + Math.sin(k * 6 + i) * 10, 50 - k * 110);
        g.scale.set(0.6 + k * 0.5);
        g.alpha = fade(k);
      }
    },
  };
}

function dust(): Effect {
  const view = new Container();
  const puffs = [0, 1, 2].map((i) => {
    const g = new Graphics();
    blobs(g, cloudBlobs(0, 0, 30, 16), 0xfffbf6, null, 0, 0.9);
    view.addChild(g);
    return { g, i };
  });
  return {
    view,
    head: false,
    update(t, reduced, facing) {
      for (const { g, i } of puffs) {
        const k = reduced ? 0.5 : cycle(t, 0.6, i / 3);
        g.position.set(-facing * (26 + k * 44), -6 - k * 14);
        g.scale.set(0.5 + k * 0.7);
        g.alpha = (1 - k) * 0.85;
      }
    },
  };
}

const FACTORIES: Record<EffectKey, () => Effect> = {
  zzz,
  sparkles,
  exclaim,
  thinkBubble,
  notes,
  steam,
  gloom,
  hearts,
  dust,
};

/**
 * Effets visuels autour du personnage. Ils ne sont pas retournés avec le rig
 * (les « Zzz » et le « ! » restent lisibles quelle que soit l'orientation).
 */
export class CharacterEffects {
  readonly view = new Container({ label: 'effects' });
  private readonly effects = new Map<EffectKey, { fx: Effect; since: number }>();
  private active = new Set<EffectKey>();

  setActive(keys: Iterable<EffectKey>, now: number): void {
    const next = new Set(keys);
    for (const key of next) {
      let entry = this.effects.get(key);
      if (!entry) {
        entry = { fx: FACTORIES[key](), since: now };
        this.effects.set(key, entry);
        this.view.addChild(entry.fx.view);
      }
      if (!this.active.has(key)) entry.since = now;
      entry.fx.view.visible = true;
    }
    for (const key of this.active) {
      if (!next.has(key)) {
        const entry = this.effects.get(key);
        if (entry) entry.fx.view.visible = false;
      }
    }
    this.active = next;
  }

  update(now: number, headTop: { x: number; y: number }, facing: 1 | -1, reduced: boolean): void {
    for (const key of this.active) {
      const entry = this.effects.get(key);
      if (!entry) continue;
      const { fx } = entry;
      if (fx.head) fx.view.position.set(headTop.x, headTop.y);
      else fx.view.position.set(0, 0);
      fx.update(now - entry.since, reduced, facing);
    }
  }

  destroy(): void {
    this.effects.clear();
    this.view.destroy({ children: true });
  }
}
