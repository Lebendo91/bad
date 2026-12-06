import type { RoomSlot, WorldObjectView } from '@kokoro/shared';
import { Container, type FederatedPointerEvent, Graphics, Point, Rectangle } from 'pixi.js';
import { ITEM_BASE_Y, WALL_ITEM_Y, WORLD_W } from '../constants';
import { damp } from '../util/math';
import { glow } from '../util/shapes';
import { drawItem } from './registry';
import type { ArtState, ItemArt, ItemEnv } from './types';

export interface ItemViewEvents {
  onTap(view: ItemView): void;
}

/**
 * Objet posé dans une pièce : dessin mis en cache, halo et léger agrandissement au survol.
 * La partie « devant » (couette) et la lumière nocturne vivent dans d'autres calques
 * mais suivent la même transformation.
 */
export class ItemView {
  readonly container = new Container();
  readonly front: Container | null;
  readonly glow: Container | null;
  readonly art: ItemArt;
  readonly mount: 'floor' | 'wall';
  private readonly halo = new Graphics();
  private hovered = false;
  private hoverK = 0;

  constructor(
    readonly object: WorldObjectView,
    readonly slot: RoomSlot,
    events: ItemViewEvents,
  ) {
    this.art = drawItem(object.itemId);
    this.mount = slot.mount;
    const { w, h } = this.art.box;
    const floor = this.mount === 'floor';
    const cy = floor ? -h / 2 : 0;
    glow(this.halo, 0, cy, w * 0.68, h * 0.66, 0xfffbf6, 0.9, 9);
    glow(this.halo, 0, cy, w * 0.6, h * 0.58, 0xf8c9d8, 0.35, 6);
    this.halo.alpha = 0;
    this.container.addChild(this.halo, this.art.body);
    this.container.position.set(slot.x * WORLD_W, floor ? ITEM_BASE_Y : WALL_ITEM_Y);
    this.container.label = `item:${object.itemId}`;

    this.front = this.art.front ?? null;
    this.glow = this.art.glow ?? null;
    for (const layer of [this.front, this.glow]) layer?.position.copyFrom(this.container.position);

    this.container.eventMode = 'static';
    this.container.cursor = 'pointer';
    this.container.hitArea = floor ? new Rectangle(-w / 2, -h, w, h) : new Rectangle(-w / 2, -h / 2, w, h);
    this.container.on('pointerover', () => {
      this.hovered = true;
    });
    this.container.on('pointerout', () => {
      this.hovered = false;
    });
    this.container.on('pointertap', (e: FederatedPointerEvent) => {
      e.stopPropagation();
      events.onTap(this);
    });
  }

  get id(): string {
    return this.object.id;
  }

  /** Sommet de l'objet, en coordonnées globales (pixels CSS du canevas). */
  anchorGlobal(): { x: number; y: number } {
    const { h } = this.art.box;
    const p = this.container.toGlobal(new Point(0, this.mount === 'floor' ? -h : -h / 2));
    return { x: p.x, y: p.y };
  }

  /** Position (coordonnées de la pièce) d'une ancre déclarée par le dessin. */
  anchor(name: 'seat' | 'sleep'): { x: number; y: number } | null {
    const a = this.art.anchors?.[name];
    if (!a) return null;
    return { x: this.container.x + a.x, y: this.container.y + a.y };
  }

  setOccupied(occupied: boolean): void {
    if (this.container.destroyed) return;
    this.art.setOccupied?.(occupied);
  }

  /** Objet pris en main par le personnage : on le retire du décor pour ne pas le voir en double. */
  setInUse(inUse: boolean): void {
    if (this.container.destroyed) return;
    this.art.body.visible = !inUse;
  }

  update(t: number, dtSec: number, base: Omit<ItemEnv, 'drawing'>, art: ArtState): void {
    const drawing = art.drawing && art.drawing.objectId === this.object.id ? art.drawing : null;
    const env: ItemEnv = { ...base, drawing, artworks: art.artworks };
    const target = this.hovered ? 1 : 0;
    this.hoverK = env.reduced ? target : damp(this.hoverK, target, 14, dtSec);
    this.halo.alpha = this.hoverK;
    const s = 1 + 0.05 * this.hoverK;
    this.container.scale.set(s);
    this.front?.scale.set(s);
    this.glow?.scale.set(s);
    if (this.glow) this.glow.visible = env.lights > 0.01;
    this.art.update?.(t, env);
  }

  destroy(): void {
    this.container.destroy({ children: true });
    this.front?.destroy({ children: true });
    this.glow?.destroy({ children: true });
  }
}
