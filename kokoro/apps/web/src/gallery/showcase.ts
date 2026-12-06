import {
  type Accessory,
  type ActivityKind,
  ANIMATION_KEYS,
  type Appearance,
  type ArtworkView,
  creationFor,
  EXPRESSIONS,
  type Expression,
  type HairStyle,
  ITEMS,
} from '@kokoro/shared';
import { Application, Container, Graphics, Text } from 'pixi.js';
import { clipFor } from '../world/animations/clips';
import { CharacterEffects } from '../world/effects/CharacterEffects';
import { drawItem, itemPalette } from '../world/items/registry';
import type { ItemArt } from '../world/items/types';
import { ChibiRig } from '../world/rig/ChibiRig';
import type { ClipContext } from '../world/rig/types';

export type ShowcaseView = 'faces' | 'hair' | 'acc' | 'anims' | 'items';

interface Cell {
  root: Container;
  tick(t: number, dt: number): void;
}

const HAIRS: HairStyle[] = ['bob', 'twintails', 'fluffy', 'spiky'];
const ACCESSORIES: Accessory[] = ['none', 'ribbon', 'beret', 'flower', 'cat_ears', 'star_clip', 'witch_hat'];
const HAIR_COLORS: Record<HairStyle, string> = { bob: '#B9A5E3', twintails: '#F4B6C2', fluffy: '#F3D9A4', spiky: '#A9D6E5' };
const HAIR_COLORS_ALT: Record<HairStyle, string> = { bob: '#A98B7A', twintails: '#C9E4F6', fluffy: '#F8C9D8', spiky: '#B9A5E3' };

/** Contexte d'animation pour la grille : accessoire tenu représentatif de chaque clip. */
const ANIM_CONTEXT: Record<string, { kind: ActivityKind | null; itemId: string | null }> = {
  eat: { kind: 'eat', itemId: 'onigiri' },
  drink: { kind: 'drink', itemId: 'bubble_tea' },
  read: { kind: 'read', itemId: 'picture_book' },
  draw: { kind: 'draw', itemId: 'easel' },
  observe: { kind: 'observe', itemId: 'flower_vase' },
  play: { kind: 'play', itemId: 'ball' },
  sit: { kind: 'listen_music', itemId: 'radio' },
  water: { kind: 'water_plants', itemId: 'flower_bed' },
  sleep: { kind: 'nap', itemId: null },
};

function label(text: string): Text {
  const t = new Text({
    text,
    style: { fontFamily: 'system-ui, sans-serif', fontSize: 13, fill: 0x6e5d80, fontWeight: '600' },
  });
  t.anchor.set(0.5, 0);
  return t;
}

function card(w: number, h: number): Graphics {
  return new Graphics()
    .roundRect(6, 6, w - 12, h - 12, 22)
    .fill(0xfffbf6)
    .stroke({ color: 0xe5dbef, width: 2 });
}

function rigCell(
  w: number,
  h: number,
  appearance: Appearance,
  expression: Expression,
  opts: { title: string; scale: number; footY: number; anim?: string; reduced: boolean; frozen?: boolean },
): Cell {
  const root = new Container();
  root.addChild(card(w, h));
  const clip = new Container();
  const mask = new Graphics().roundRect(8, 8, w - 16, h - 16, 20).fill(0xffffff);
  clip.addChild(mask);
  clip.mask = mask;
  root.addChild(clip);
  const rig = new ChibiRig(appearance, expression);
  rig.setReducedMotion(opts.reduced);
  rig.view.scale.set(opts.scale);
  rig.view.position.set(w / 2, opts.footY);
  clip.addChild(rig.view);
  const fx = new CharacterEffects();
  fx.view.scale.set(opts.scale);
  fx.view.position.set(w / 2, opts.footY);
  clip.addChild(fx.view);
  const title = label(opts.title);
  title.position.set(w / 2, h - 34);
  root.addChild(title);
  const animKey = (opts.anim ?? 'idle') as (typeof ANIMATION_KEYS)[number];
  const extra = ANIM_CONTEXT[animKey] ?? { kind: null, itemId: null };
  const palette = extra.itemId ? itemPalette(extra.itemId) : null;
  rig.setItem(extra.itemId, palette);
  const ctx: ClipContext = { reduced: opts.reduced, activityKind: extra.kind, itemId: extra.itemId, seat: null, itemPalette: palette };
  const start = performance.now() / 1000;
  return {
    root,
    tick(now, dt) {
      const t = opts.frozen ? 1 : now;
      const pose = clipFor(animKey).pose(opts.frozen ? 1 : t - start, ctx);
      rig.applyPose(pose, t, dt);
      fx.setActive(pose.effects, t);
      const head = fx.view.toLocal(rig.headTop.getGlobalPosition());
      fx.update(t, { x: head.x, y: head.y }, 1, opts.reduced);
    },
  };
}

function itemCell(w: number, h: number, itemId: string, reduced: boolean): Cell {
  const root = new Container();
  root.addChild(card(w, h));
  const art: ItemArt = drawItem(itemId);
  const holder = new Container();
  holder.addChild(art.body);
  if (art.front) holder.addChild(art.front);
  if (art.glow) holder.addChild(art.glow);
  art.setOccupied?.(false);
  const def = ITEMS[itemId];
  const wall = def?.mount === 'wall';
  const availW = w - 40;
  const availH = h - 80;
  const s = Math.min(1, availW / art.box.w, availH / art.box.h);
  holder.scale.set(s);
  holder.position.set(w / 2, wall ? 16 + availH / 2 : 18 + availH);
  if (!wall) {
    const ground = new Graphics().roundRect(24, 18 + availH - 2, w - 48, 6, 3).fill({ color: 0xe9e1f7, alpha: 0.9 });
    root.addChild(ground);
  }
  root.addChild(holder);
  const title = label(def ? def.name : `${itemId} (inconnu)`);
  title.position.set(w / 2, h - 34);
  root.addChild(title);
  return {
    root,
    tick(t) {
      // Chevalet : un dessin qui se fait en boucle (12 s) ; corde : quatre créations d'exemple.
      const progress = reduced ? 0.66 : (t % 12) / 12;
      art.update?.(t, { reduced, hour: 21, lights: 0.6, drawing: { ...SAMPLE_CREATION, progress }, artworks: SAMPLE_ARTWORKS });
    },
  };
}

const SAMPLE_CREATION = creationFor(4242, Date.UTC(2026, 11, 6, 15));
const SAMPLE_ARTWORKS: ArtworkView[] = [0, 1, 2, 3].map((i) => ({
  id: `sample-${i}`,
  ...creationFor(4242, Date.UTC(2026, 11, 1 + i, 15)),
  itemId: 'easel',
  createdAt: new Date(Date.UTC(2026, 11, 1 + i, 16)).toISOString(),
}));

/** Planches de contrôle visuel (visages, coiffures, accessoires, animations, objets). */
export async function mountShowcase(
  host: HTMLElement,
  view: ShowcaseView,
  appearance: Appearance,
  expression: Expression,
  reduced: boolean,
): Promise<() => void> {
  const app = new Application();
  const width = Math.max(320, host.clientWidth);
  const height = Math.max(320, host.clientHeight);
  await app.init({ width, height, antialias: true, autoDensity: true, resolution: Math.min(2, window.devicePixelRatio || 1), background: 0xf6f0fb });
  host.appendChild(app.canvas);
  app.canvas.style.display = 'block';

  const cells: Cell[] = [];
  const grid = (count: number, cols: number): { w: number; h: number; place: (i: number) => { x: number; y: number } } => {
    const rows = Math.ceil(count / cols);
    const w = Math.floor(width / cols);
    const h = Math.floor(height / rows);
    return { w, h, place: (i) => ({ x: (i % cols) * w, y: Math.floor(i / cols) * h }) };
  };

  if (view === 'faces') {
    const g = grid(EXPRESSIONS.length, 5);
    const scale = Math.min(g.w / 215, (g.h - 48) / 205);
    EXPRESSIONS.forEach((expr, i) => {
      // Gros plan figé (temps constant) : pas de clignement pendant la capture.
      const cell = rigCell(g.w, g.h, appearance, expr, { title: expr, scale, footY: 18 + 300 * scale, reduced: true, frozen: true });
      cell.root.position.copyFrom(g.place(i));
      cells.push(cell);
    });
  } else if (view === 'hair') {
    // Deux rangées : couleurs de base, puis variantes, pour vérifier que hairColor est bien appliqué.
    const g = grid(HAIRS.length * 2, 4);
    const scale = Math.min((g.h - 64) / 330, (g.w - 24) / 300);
    [HAIR_COLORS, HAIR_COLORS_ALT].forEach((colors, row) => {
      HAIRS.forEach((hair, i) => {
        const cell = rigCell(g.w, g.h, { ...appearance, hairStyle: hair, hairColor: colors[hair], accessory: 'none' }, expression, {
          title: `${hair} ${colors[hair]}`,
          scale,
          footY: g.h - 44,
          reduced,
        });
        cell.root.position.copyFrom(g.place(row * HAIRS.length + i));
        cells.push(cell);
      });
    });
  } else if (view === 'acc') {
    const g = grid(ACCESSORIES.length, 3);
    ACCESSORIES.forEach((acc, i) => {
      const scale = Math.min((g.h - 80) / 345, (g.w - 40) / 260);
      const cell = rigCell(g.w, g.h, { ...appearance, accessory: acc }, expression, { title: acc, scale, footY: g.h - 50, reduced });
      cell.root.position.copyFrom(g.place(i));
      cells.push(cell);
    });
  } else if (view === 'anims') {
    const g = grid(ANIMATION_KEYS.length, 6);
    ANIMATION_KEYS.forEach((anim, i) => {
      const scale = Math.min((g.h - 60) / 330, (g.w - 30) / 230);
      const cell = rigCell(g.w, g.h, appearance, anim === 'sleep' ? 'asleep' : expression, { title: anim, scale, footY: g.h - 44, anim, reduced });
      cell.root.position.copyFrom(g.place(i));
      cells.push(cell);
    });
  } else {
    const ids = [...Object.keys(ITEMS), 'objet_inconnu'];
    const g = grid(ids.length, 9);
    ids.forEach((id, i) => {
      const cell = itemCell(g.w, g.h, id, reduced);
      cell.root.position.copyFrom(g.place(i));
      cells.push(cell);
    });
  }
  for (const c of cells) app.stage.addChild(c.root);
  const tick = (): void => {
    const t = performance.now() / 1000;
    for (const c of cells) c.tick(t, app.ticker.deltaMS / 1000);
  };
  app.ticker.add(tick);
  return () => {
    app.ticker.remove(tick);
    app.destroy({ removeView: true, releaseGlobalResources: true }, { children: true });
  };
}
