import { type DayPhase, ITEMS, ROOMS, type RoomId, type RoomSlot, type RoomView } from '@kokoro/shared';
import { Container, type FederatedPointerEvent, Graphics, Rectangle } from 'pixi.js';
import { ITEM_BASE_Y, SLOT_BOX, WALL_ITEM_Y, WORLD_W } from '../constants';
import { ItemView } from '../items/ItemView';
import type { ArtState, ItemEnv } from '../items/types';
import { PHASE_HOUR, phaseMood } from '../time/sky';
import { mix } from '../util/color';
import { line } from '../util/shapes';
import { GardenBackdrop } from './GardenBackdrop';
import { RoomWindow, type WindowSpec } from './RoomWindow';
import { buildRoomDecor, type DoorTarget, doorwayBox, drawDoorway } from './roomDecor';
import { drawBaseboard, drawFloor, drawWallpaper, floorColors, wallColors } from './surfaces';

export interface RoomSceneEvents {
  onObjectTap(item: ItemView): void;
  onSlotTap(roomId: RoomId, slotId: string): void;
  /** Toucher une porte : aller voir la pièce voisine. */
  onDoorTap(roomId: RoomId): void;
}

const WINDOWS: Partial<Record<RoomId, WindowSpec>> = {
  // Grande verrière d'atelier, entre les deux petits cadres muraux.
  atelier: { x: 930, y: 110, w: 220, h: 270, shape: 'arch', panes: 'grid', curtain: 0xd8ccf0, curtainStyle: 'tied' },
  bedroom: { x: 870, y: 130, w: 210, h: 240, shape: 'arch', panes: 'cross', curtain: 0xf8c9d8, curtainStyle: 'tied' },
  living: { x: 690, y: 150, w: 290, h: 210, shape: 'rect', panes: 'grid', curtain: 0xf9c6a8, curtainStyle: 'valance' },
  kitchen: { x: 930, y: 150, w: 210, h: 200, shape: 'round', panes: 'cross', curtain: 0xf4b6c2, curtainStyle: 'cafe' },
};

const ORDERED: RoomId[] = Object.values(ROOMS)
  .sort((a, b) => a.order - b.order)
  .map((r) => r.id);

interface SlotMarker {
  view: Graphics;
  slot: RoomSlot;
  rect: { x: number; y: number; w: number; h: number };
  label: string;
}

/** Zone accessible d'une pièce, en coordonnées du monde. */
export interface RoomA11yTarget {
  key: string;
  label: string;
  rect: { x: number; y: number; w: number; h: number };
  item: ItemView | null;
  slotId: string | null;
}

/**
 * Une pièce complète. Le décor statique est reconstruit seulement quand le papier peint,
 * le sol ou les objets changent ; l'heure ne touche que le ciel, le voile et les lumières.
 */
export class RoomScene {
  readonly root: Container;
  readonly actorLayer = new Container({ label: 'actor' });
  readonly fxLayer = new Container({ label: 'fx' });
  private readonly background = new Container({ label: 'background' });
  /** Zones invisibles sur les portes, sous les objets (un objet devant une porte reste prioritaire). */
  private readonly doors = new Container({ label: 'doors' });
  private readonly objectsBack = new Container({ label: 'objects' });
  private readonly objectsFront = new Container({ label: 'objects-front' });
  private readonly tint = new Graphics();
  private readonly veil = new Graphics();
  private readonly lights = new Container({ label: 'lights' });
  private readonly decorLayer = new Container({ label: 'decor-slots' });
  private readonly items = new Map<string, ItemView>();
  private window: RoomWindow | null = null;
  private garden: GardenBackdrop | null = null;
  private decorGlow: Container | null = null;
  private markers: SlotMarker[] = [];
  private backgroundKey = '';
  private objectsKey = '';
  private wallBase = 0xfbf3e4;
  private phase: DayPhase = 'afternoon';
  private hour = PHASE_HOUR.afternoon;
  private lightLevel = 0;
  private decorEnabled = false;
  private highlight: Set<string> | null = null;

  constructor(
    readonly id: RoomId,
    private readonly events: RoomSceneEvents,
  ) {
    this.root = new Container({ label: `room:${id}` });
    const r = 4000;
    this.tint.rect(-r, -r, r * 2, r * 2).fill(0xffffff);
    this.tint.blendMode = 'multiply';
    this.veil.rect(-r, -r, r * 2, r * 2).fill(0xffffff);
    this.root.addChild(
      this.background,
      this.doors,
      this.objectsBack,
      this.actorLayer,
      this.objectsFront,
      this.tint,
      this.veil,
      this.lights,
      this.fxLayer,
      this.decorLayer,
    );
    this.decorLayer.visible = false;
    // Calques purement visuels posés au-dessus du personnage et des objets : comme le stage est
    // interactif, tout son contenu est testé au toucher. Sans cela, la teinte de nuit (qui couvre
    // toute la pièce) capterait chaque toucher.
    for (const layer of [this.tint, this.veil, this.lights, this.fxLayer]) layer.eventMode = 'none';
  }

  get outdoor(): boolean {
    return ROOMS[this.id].outdoor;
  }

  /** Couleur de fond du canevas quand cette pièce est affichée (évite toute bande). */
  get backgroundColor(): number {
    return this.garden ? this.garden.background : this.wallBase;
  }

  setData(view: RoomView | null, all: ReadonlyMap<RoomId, RoomView>): void {
    const def = ROOMS[this.id];
    const wallpaper = view?.wallpaper ?? def.defaultWallpaper;
    const floor = view?.floor ?? def.defaultFloor;
    const idx = ORDERED.indexOf(this.id);
    const left = ORDERED[idx - 1];
    const right = ORDERED[idx + 1];
    const neighborKey = (id: RoomId | undefined): string =>
      id ? `${all.get(id)?.wallpaper ?? ROOMS[id].defaultWallpaper}/${all.get(id)?.floor ?? ROOMS[id].defaultFloor}` : '-';
    const bgKey = `${wallpaper}|${floor}|${neighborKey(left)}|${neighborKey(right)}`;
    if (bgKey !== this.backgroundKey) {
      this.backgroundKey = bgKey;
      this.buildBackground(wallpaper, floor, left, right, all);
    }
    const objects = view?.objects ?? [];
    const objKey = objects
      .map((o) => `${o.id}:${o.itemId}:${o.slotId}`)
      .sort()
      .join(',');
    if (objKey !== this.objectsKey) {
      this.objectsKey = objKey;
      this.buildObjects(view);
    }
  }

  /** Objets (ou emplacements en mode décoration) dans l'ordre visuel, pour le calque accessible. */
  a11yTargets(): RoomA11yTarget[] {
    const out: RoomA11yTarget[] = [];
    for (const item of this.items.values()) {
      const { w, h } = item.art.box;
      const x = item.container.x - w / 2;
      const y = item.mount === 'floor' ? item.container.y - h : item.container.y - h / 2;
      const def = ITEMS[item.object.itemId];
      const name = def?.name ?? 'Objet';
      const label = !this.decorEnabled ? name : def?.fixed ? `${name} (meuble fixe)` : `${name} : choisir pour déplacer`;
      out.push({ key: `obj:${item.id}`, label, rect: { x, y, w, h }, item, slotId: null });
    }
    if (this.decorEnabled) {
      for (const m of this.markers) out.push({ key: `slot:${m.slot.id}`, label: m.label, rect: m.rect, item: null, slotId: m.slot.id });
    }
    return out.sort((a, b) => a.rect.x - b.rect.x);
  }

  getItem(objectId: string): ItemView | null {
    return this.items.get(objectId) ?? null;
  }

  setClock(phase: DayPhase, hour: number): void {
    this.phase = phase;
    this.hour = hour;
    const mood = phaseMood(phase);
    const multiply = this.outdoor ? mix(mood.multiply, 0xffffff, 0.35) : mood.multiply;
    this.tint.tint = multiply;
    this.tint.visible = multiply !== 0xffffff;
    this.veil.tint = mood.veil;
    this.veil.alpha = mood.veilAlpha;
    this.veil.visible = mood.veilAlpha > 0;
    this.lightLevel = mood.lights;
    this.window?.setHour(hour);
    this.garden?.setHour(hour);
    if (this.decorGlow) {
      this.decorGlow.visible = mood.lights > 0;
      this.decorGlow.alpha = mood.lights;
    }
    if (this.garden) {
      this.garden.glow.visible = phase === 'night' || phase === 'evening';
      this.garden.glow.alpha = phase === 'night' ? 1 : 0.6;
    }
  }

  /** Décalage du paysage lointain (fenêtres), en unités du monde. */
  setParallax(dx: number): void {
    this.window?.setParallax(dx);
  }

  setDecor(enabled: boolean, slots: string[] | undefined): void {
    this.decorEnabled = enabled;
    this.highlight = slots ? new Set(slots) : null;
    this.buildMarkers();
  }

  update(t: number, dtSec: number, reduced: boolean, art: ArtState): void {
    const env: Omit<ItemEnv, 'drawing'> = { reduced, hour: this.hour, lights: this.lightLevel, artworks: art.artworks };
    this.window?.update(t, reduced);
    this.garden?.update(t, reduced);
    for (const item of this.items.values()) item.update(t, dtSec, env, art);
    if (this.decorEnabled) {
      const a = reduced ? 1 : 0.75 + 0.25 * Math.sin(t * 3);
      for (const m of this.markers) m.view.alpha = a;
    }
  }

  destroy(): void {
    for (const item of this.items.values()) item.destroy();
    this.items.clear();
    this.window?.destroy();
    this.garden?.destroy();
    this.root.destroy({ children: true });
  }

  private buildBackground(wallpaper: string, floor: string, left: RoomId | undefined, right: RoomId | undefined, all: ReadonlyMap<RoomId, RoomView>): void {
    this.window?.destroy();
    this.window = null;
    this.garden?.destroy();
    this.garden = null;
    if (this.decorGlow) {
      this.decorGlow.destroy({ children: true });
      this.decorGlow = null;
    }
    for (const c of this.background.removeChildren()) c.destroy({ children: true });

    if (this.outdoor) {
      this.garden = new GardenBackdrop();
      this.background.addChild(this.garden.back);
      this.lights.addChildAt(this.garden.glow, 0);
      this.setClock(this.phase, this.hour);
      return;
    }

    const wall = wallColors(wallpaper);
    this.wallBase = wall.base;
    const g = new Graphics();
    drawWallpaper(g, wallpaper);
    this.background.addChild(g);
    const spec = WINDOWS[this.id];
    if (spec) {
      this.window = new RoomWindow(spec);
      this.background.addChild(this.window.view);
    }
    const lower = new Graphics();
    drawBaseboard(lower, wall.accent);
    drawFloor(lower, floor);
    const doorTarget = (id: RoomId): DoorTarget => {
      if (ROOMS[id].outdoor) return { kind: 'garden' };
      const v = all.get(id);
      return {
        kind: 'indoor',
        wall: wallColors(v?.wallpaper ?? ROOMS[id].defaultWallpaper),
        floor: floorColors(v?.floor ?? ROOMS[id].defaultFloor),
      };
    };
    if (left) drawDoorway(lower, 'left', doorTarget(left));
    if (right) drawDoorway(lower, 'right', doorTarget(right));
    this.buildDoorZones(left, right);
    this.background.addChild(lower);
    const decor = buildRoomDecor(this.id);
    this.background.addChild(decor.back);
    if (decor.glow) {
      this.decorGlow = decor.glow;
      this.lights.addChildAt(decor.glow, 0);
    }
    this.setClock(this.phase, this.hour);
  }

  private buildDoorZones(left: RoomId | undefined, right: RoomId | undefined): void {
    for (const child of this.doors.removeChildren()) child.destroy();
    for (const [side, target] of [
      ['left', left],
      ['right', right],
    ] as const) {
      if (!target) continue;
      const { x, y, w, h } = doorwayBox(side);
      const zone = new Graphics();
      zone.label = `door:${target}`;
      zone.hitArea = new Rectangle(x, y, w, h);
      zone.eventMode = 'static';
      zone.cursor = 'pointer';
      zone.on('pointertap', (event: FederatedPointerEvent) => {
        event.stopPropagation();
        this.events.onDoorTap(target);
      });
      this.doors.addChild(zone);
    }
  }

  private buildObjects(view: RoomView | null): void {
    for (const item of this.items.values()) item.destroy();
    this.items.clear();
    const slots = new Map(ROOMS[this.id].slots.map((s) => [s.id, s]));
    const placed = (view?.objects ?? [])
      .map((o) => ({ o, slot: slots.get(o.slotId) }))
      .filter((p): p is { o: (typeof p)['o']; slot: RoomSlot } => p.slot !== undefined);
    // Mur d'abord, puis tapis, puis le reste de gauche à droite.
    const rank = (itemId: string, slot: RoomSlot): number => (slot.mount === 'wall' ? 0 : itemId === 'cloud_rug' ? 1 : 2);
    placed.sort((a, b) => rank(a.o.itemId, a.slot) - rank(b.o.itemId, b.slot) || a.slot.x - b.slot.x);
    for (const { o, slot } of placed) {
      const item = new ItemView(o, slot, { onTap: (v) => this.events.onObjectTap(v) });
      this.items.set(o.id, item);
      this.objectsBack.addChild(item.container);
      if (item.front) this.objectsFront.addChild(item.front);
      if (item.glow) this.lights.addChild(item.glow);
    }
    this.buildMarkers();
  }

  private buildMarkers(): void {
    for (const c of this.decorLayer.removeChildren()) c.destroy();
    this.markers = [];
    this.decorLayer.visible = this.decorEnabled;
    if (!this.decorEnabled) return;
    const occupied = new Map<string, ItemView>();
    for (const item of this.items.values()) occupied.set(item.slot.id, item);
    for (const slot of ROOMS[this.id].slots) {
      if (this.highlight && !this.highlight.has(slot.id)) continue;
      const item = occupied.get(slot.id);
      const box = item ? { w: item.art.box.w + 16, h: item.art.box.h + 16 } : SLOT_BOX[slot.size];
      const x = slot.x * WORLD_W;
      const floor = slot.mount === 'floor';
      const y = floor ? ITEM_BASE_Y - box.h + 10 : WALL_ITEM_Y - box.h / 2;
      const g = new Graphics();
      g.roundRect(x - box.w / 2, y, box.w, box.h, 24).fill({ color: 0xd8ccf0, alpha: item ? 0.12 : 0.28 });
      g.roundRect(x - box.w / 2, y, box.w, box.h, 24).stroke(line(0x9b86d6, 3.5, 0.9));
      const cy = item ? y + 26 : y + box.h / 2;
      g.circle(x, cy, 20)
        .fill(0xffffff)
        .stroke(line(0x9b86d6, 3, 1));
      g.moveTo(x - 9, cy)
        .lineTo(x + 9, cy)
        .moveTo(x, cy - 9)
        .lineTo(x, cy + 9)
        .stroke(line(0x9b86d6, 4, 1));
      g.eventMode = 'static';
      g.cursor = 'pointer';
      g.hitArea = new Rectangle(x - box.w / 2, y, box.w, box.h);
      g.on('pointertap', (e: FederatedPointerEvent) => {
        e.stopPropagation();
        this.events.onSlotTap(this.id, slot.id);
      });
      const itemName = item ? (ITEMS[item.object.itemId]?.name ?? 'objet') : null;
      const where = slot.mount === 'wall' ? 'au mur' : 'au sol';
      const label = itemName ? `Emplacement ${where} : ${itemName}` : `Emplacement libre ${where}`;
      this.markers.push({ view: g, slot, rect: { x: x - box.w / 2, y, w: box.w, h: box.h }, label });
      this.decorLayer.addChild(g);
    }
  }
}
