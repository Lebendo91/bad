import {
  type AnimationKey,
  type ArtworkSubject,
  type CharacterView,
  type DayPhase,
  type Expression,
  ROOM_IDS,
  type RoomId,
  type RoomView,
  type WorldView,
} from '@kokoro/shared';
import { Application, Container, type FederatedPointerEvent, Rectangle, type Ticker } from 'pixi.js';
import { A11yOverlay, type A11yTarget } from './a11y/A11yOverlay';
import { CharacterActor, type ObjectLookup } from './character/CharacterActor';
import { WORLD_H, WORLD_W } from './constants';
import type { ItemView } from './items/ItemView';
import type { ArtState } from './items/types';
import { RoomScene } from './rooms/RoomScene';
import { HandDrawnLook } from './style/HandDrawnLook';
import { PHASE_HOUR } from './time/sky';
import { clamp, damp } from './util/math';

export interface WorldRendererOptions {
  container: HTMLElement;
  reducedMotion?: boolean;
  /** Coordonnées CSS relatives au conteneur. */
  onObjectTap?: (objectId: string, anchor: { x: number; y: number }) => void;
  onCharacterTap?: (anchor: { x: number; y: number }) => void;
  /** Mode décoration uniquement. */
  onSlotTap?: (roomId: RoomId, slotId: string) => void;
  onViewedRoomChange?: (roomId: RoomId) => void;
  /** Porte touchée : la pièce voisine de ce côté. */
  onDoorTap?: (roomId: RoomId) => void;
}

/** En dessous de ce rapport largeur/hauteur, la scène est cadrée sur la hauteur et la caméra suit le personnage. */
const PORTRAIT_ASPECT = 1.15;
/** Hauteur logique toujours visible en paysage, même sur un écran très large (fenêtres, pieds et ombre). */
const MIN_VISIBLE_H = 720;
const FADE_SEC = 0.35;
/** Déplacement (px) au-delà duquel un appui devient un glissement de caméra. */
const DRAG_THRESHOLD = 8;
/** Après un glissement manuel, la caméra reprend le suivi au bout de ce délai. */
const MANUAL_CAMERA_MS = 5000;

interface Fade {
  from: RoomScene;
  start: number;
}

/**
 * Moteur de rendu du monde : quatre pièces vectorielles, un personnage animé,
 * une caméra qui s'adapte au conteneur. Aucune image externe.
 */
export class WorldRenderer {
  private readonly app = new Application();
  /** Conteneur interne : canevas + calque accessible superposé. */
  private readonly host = document.createElement('div');
  private readonly a11y = new A11yOverlay('Personnage et objets de la pièce');
  private readonly camera = new Container({ label: 'camera' });
  private readonly rooms = new Map<RoomId, RoomScene>();
  private readonly roomViews = new Map<RoomId, RoomView>();
  private readonly options: WorldRendererOptions;
  private resizeObserver: ResizeObserver | null = null;
  private actor: CharacterActor | null = null;
  private world: WorldView | null = null;
  private serverOffset = 0;
  private look: HandDrawnLook | null = null;
  private parallax = 0;
  private drawingActivity: { objectId: string; subject: ArtworkSubject; seed: number; startedAt: number; endsAt: number } | null = null;
  private target: RoomId | 'follow' = 'follow';
  private viewed: RoomId = 'bedroom';
  private fade: Fade | null = null;
  private reduced: boolean;
  private manualClock: { phase: DayPhase; hour: number } | null = null;
  private clockKey = '';
  private decor: { enabled: boolean; slots: string[] | undefined } = { enabled: false, slots: undefined };
  private scale = 1;
  private offsetY = 0;
  private viewW = 0;
  private viewH = 0;
  private camX = 0;
  private camSnap = true;
  private manualCamUntil = 0;
  private drag: { id: number; startX: number; camX: number; moved: boolean } | null = null;
  private suppressTap = false;
  private destroyed = false;
  private readonly tick = (ticker: Ticker): void => this.update(ticker);

  private constructor(options: WorldRendererOptions) {
    this.options = options;
    this.reduced = options.reducedMotion ?? false;
  }

  static async create(options: WorldRendererOptions): Promise<WorldRenderer> {
    const renderer = new WorldRenderer(options);
    await renderer.init();
    return renderer;
  }

  setWorld(world: WorldView): void {
    this.world = world;
    this.roomViews.clear();
    for (const room of world.rooms) this.roomViews.set(room.id, room);
    for (const id of ROOM_IDS) this.rooms.get(id)?.setData(this.roomViews.get(id) ?? null, this.roomViews);
    this.applyBackground();
  }

  /** Créations et dessin en cours, pour le chevalet et la corde à dessins. */
  private artState(nowMs: number): ArtState {
    const artworks = this.world?.artworks ?? [];
    const a = this.drawingActivity;
    if (!a) return { drawing: null, artworks };
    const span = Math.max(1, a.endsAt - a.startedAt);
    const progress = Math.max(0, Math.min(1, (nowMs + this.serverOffset - a.startedAt) / span));
    return { drawing: { objectId: a.objectId, subject: a.subject, seed: a.seed, progress }, artworks };
  }

  setCharacter(character: CharacterView): void {
    const server = Date.parse(character.serverTime);
    if (Number.isFinite(server)) this.serverOffset = server - Date.now();
    const act = character.activity;
    this.drawingActivity =
      act.creation && act.objectId ? { objectId: act.objectId, ...act.creation, startedAt: Date.parse(act.startedAt), endsAt: Date.parse(act.endsAt) } : null;
    if (!this.actor) {
      this.actor = new CharacterActor(
        character,
        (objectId) => this.lookupObject(objectId),
        () => this.handleCharacterTap(),
      );
      this.actor.setReducedMotion(this.reduced);
      this.attachActor(this.actor.roomId);
      this.camSnap = true;
    } else {
      this.actor.setCharacter(character);
    }
    if (!this.manualClock) this.applyClock(character.dayPhase, localHour());
    if (this.target === 'follow') this.showRoom(this.actor.roomId, false);
  }

  setViewedRoom(target: RoomId | 'follow'): void {
    this.target = target;
    this.manualCamUntil = 0;
    const room = target === 'follow' ? (this.actor?.roomId ?? this.viewed) : target;
    this.showRoom(room, true);
  }

  getViewedRoom(): RoomId {
    return this.viewed;
  }

  playReaction(animation: AnimationKey, expression: Expression, durationMs?: number): void {
    this.actor?.playReaction(animation, expression, durationMs, Date.now());
  }

  setTalking(talking: boolean): void {
    this.actor?.setTalking(talking);
  }

  setThinking(thinking: boolean): void {
    this.actor?.setThinking(thinking);
  }

  setDecorMode(enabled: boolean, highlightSlots?: string[]): void {
    this.decor = { enabled, slots: highlightSlots };
    for (const room of this.rooms.values()) room.setDecor(enabled, highlightSlots);
  }

  setClock(phase: DayPhase, localHourValue: number): void {
    this.manualClock = { phase, hour: localHourValue };
    this.applyClock(phase, localHourValue);
  }

  /** Sommet de la tête en coordonnées CSS du conteneur, ou null si le personnage n'est pas dans la pièce affichée. */
  getCharacterAnchor(): { x: number; y: number } | null {
    if (!this.actor || this.actor.roomId !== this.viewed || this.destroyed) return null;
    return this.actor.headTopGlobal();
  }

  setReducedMotion(reduced: boolean): void {
    this.reduced = reduced;
    this.actor?.setReducedMotion(reduced);
    this.camSnap = true;
  }

  destroy(): void {
    if (this.destroyed) return;
    this.destroyed = true;
    this.resizeObserver?.disconnect();
    this.resizeObserver = null;
    this.app.ticker?.remove(this.tick);
    this.app.renderer?.off('resize', this.layout, this);
    this.actor?.destroy();
    this.actor = null;
    this.look?.destroy();
    this.look = null;
    for (const room of this.rooms.values()) room.destroy();
    this.rooms.clear();
    this.app.destroy({ removeView: true, releaseGlobalResources: true }, { children: true });
    this.a11y.destroy();
    this.host.remove();
  }

  private async init(): Promise<void> {
    const { container } = this.options;
    const width = Math.max(1, container.clientWidth);
    const height = Math.max(1, container.clientHeight);
    await this.app.init({
      width,
      height,
      antialias: true,
      autoDensity: true,
      resolution: Math.min(2, window.devicePixelRatio || 1),
      background: 0xfbf3e4,
      preference: 'webgl',
      autoStart: true,
    });
    const canvas = this.app.canvas;
    canvas.style.display = 'block';
    canvas.style.width = '100%';
    canvas.style.height = '100%';
    canvas.setAttribute('aria-hidden', 'true');
    Object.assign(this.host.style, { position: 'relative', width: '100%', height: '100%', overflow: 'hidden' });
    this.host.append(canvas, this.a11y.element);
    container.appendChild(this.host);

    for (const id of ROOM_IDS) {
      const room = new RoomScene(id, {
        onObjectTap: (item) => this.handleObjectTap(item),
        onSlotTap: (roomId, slotId) => {
          if (!this.consumeDrag()) this.options.onSlotTap?.(roomId, slotId);
        },
        onDoorTap: (roomId) => {
          if (!this.consumeDrag()) this.options.onDoorTap?.(roomId);
        },
      });
      room.setData(null, this.roomViews);
      room.root.visible = false;
      this.rooms.set(id, room);
      this.camera.addChild(room.root);
    }
    const first = this.rooms.get(this.viewed);
    if (first) first.root.visible = true;
    this.applyClock('afternoon', PHASE_HOUR.afternoon);
    this.app.stage.addChild(this.camera);
    this.look = new HandDrawnLook(this.app.stage, this.camera);
    this.setupPointer();

    this.app.renderer.on('resize', this.layout, this);
    this.resizeObserver = new ResizeObserver(() => {
      const w = Math.max(1, container.clientWidth);
      const h = Math.max(1, container.clientHeight);
      if (w !== this.app.screen.width || h !== this.app.screen.height) this.app.renderer.resize(w, h);
    });
    this.resizeObserver.observe(container);
    this.layout();
    this.app.ticker.add(this.tick);
  }

  private setupPointer(): void {
    const stage = this.app.stage;
    stage.eventMode = 'static';
    stage.hitArea = new Rectangle(0, 0, 1, 1);
    stage.on('pointerdown', (e: FederatedPointerEvent) => {
      if (!this.portrait()) return;
      this.drag = { id: e.pointerId, startX: e.global.x, camX: this.camX, moved: false };
    });
    stage.on('globalpointermove', (e: FederatedPointerEvent) => {
      const d = this.drag;
      if (!d || e.pointerId !== d.id) return;
      const dx = e.global.x - d.startX;
      if (!d.moved && Math.abs(dx) < DRAG_THRESHOLD) return;
      d.moved = true;
      this.camX = this.clampCam(d.camX - dx / this.scale);
      this.manualCamUntil = performance.now() + MANUAL_CAMERA_MS;
    });
    const end = (e: FederatedPointerEvent): void => {
      if (!this.drag || e.pointerId !== this.drag.id) return;
      this.suppressTap = this.drag.moved;
      this.drag = null;
      // Le « tap » est émis juste après « pointerup » : on oublie le glissement ensuite.
      queueMicrotask(() => {
        this.suppressTap = false;
      });
    };
    stage.on('pointerup', end);
    stage.on('pointerupoutside', end);
  }

  private consumeDrag(): boolean {
    return this.suppressTap || (this.drag?.moved ?? false);
  }

  private handleObjectTap(item: ItemView): void {
    if (this.consumeDrag()) return;
    // En décoration aussi : toucher un objet le choisit pour le déplacer ou le ranger.
    this.options.onObjectTap?.(item.id, item.anchorGlobal());
  }

  private handleCharacterTap(): void {
    if (this.consumeDrag() || !this.actor) return;
    this.options.onCharacterTap?.(this.actor.headTopGlobal());
  }

  private lookupObject(objectId: string): ObjectLookup | null {
    if (!this.world) return null;
    for (const room of this.world.rooms) {
      const placed = room.objects.find((o) => o.id === objectId);
      if (placed) return { itemId: placed.itemId, view: this.rooms.get(room.id)?.getItem(objectId) ?? null };
      const stored = room.stored.find((o) => o.id === objectId);
      if (stored) return { itemId: stored.itemId, view: null };
    }
    return null;
  }

  private applyClock(phase: DayPhase, hour: number): void {
    const key = `${phase}:${hour.toFixed(2)}`;
    if (key === this.clockKey) return;
    this.clockKey = key;
    for (const room of this.rooms.values()) room.setClock(phase, hour);
    this.applyBackground();
  }

  private applyBackground(): void {
    const room = this.rooms.get(this.viewed);
    if (room && this.app.renderer) this.app.renderer.background.color = room.backgroundColor;
  }

  private attachActor(roomId: RoomId): void {
    const actor = this.actor;
    const room = this.rooms.get(roomId);
    if (!actor || !room) return;
    if (actor.root.parent !== room.actorLayer) room.actorLayer.addChild(actor.root);
    if (actor.effects.view.parent !== room.fxLayer) room.fxLayer.addChild(actor.effects.view);
  }

  private showRoom(roomId: RoomId, animate: boolean): void {
    if (roomId === this.viewed) return;
    const previous = this.rooms.get(this.viewed);
    const next = this.rooms.get(roomId);
    if (!next) return;
    this.viewed = roomId;
    if (previous && animate && !this.reduced) {
      if (this.fade) this.fade.from.root.visible = false;
      this.fade = { from: previous, start: performance.now() };
      next.root.alpha = 0;
      this.camera.setChildIndex(next.root, this.camera.children.length - 1);
    } else if (previous) {
      previous.root.visible = false;
      this.fade = null;
      next.root.alpha = 1;
    }
    next.root.visible = true;
    this.camSnap = true;
    this.manualCamUntil = 0;
    this.applyBackground();
    this.options.onViewedRoomChange?.(roomId);
  }

  private portrait(): boolean {
    return this.viewW / Math.max(1, this.viewH) < PORTRAIT_ASPECT;
  }

  private layout(): void {
    const w = this.app.screen.width;
    const h = this.app.screen.height;
    this.viewW = w;
    this.viewH = h;
    this.app.stage.hitArea = new Rectangle(0, 0, w, h);
    this.look?.resize(w, h);
    if (this.portrait()) {
      this.scale = h / WORLD_H;
      this.offsetY = 0;
    } else {
      // Très large : on cesse de remplir la largeur pour ne pas couper fenêtres et objets muraux ;
      // le décor déborde sur les côtés (BLEED_SIDE) au lieu de laisser des bandes.
      this.scale = Math.min(w / WORLD_W, h / MIN_VISIBLE_H);
      const extra = h - WORLD_H * this.scale;
      // Espace en trop : on montre davantage de mur. Espace manquant : on rogne autant le haut du mur que le sol sous les pieds.
      this.offsetY = extra > 0 ? extra * 0.55 : extra * 0.5;
    }
    this.camera.scale.set(this.scale);
    this.camSnap = true;
    this.updateCamera(0);
  }

  private visibleWorldWidth(): number {
    return this.viewW / this.scale;
  }

  private clampCam(x: number): number {
    return clamp(x, 0, Math.max(0, WORLD_W - this.visibleWorldWidth()));
  }

  private updateCamera(dt: number): void {
    const visible = this.visibleWorldWidth();
    let targetX: number;
    if (visible >= WORLD_W) {
      targetX = (WORLD_W - visible) / 2;
      this.camX = targetX;
    } else {
      if (performance.now() < this.manualCamUntil || this.drag?.moved) {
        targetX = this.camX;
      } else {
        const focus = this.actor && this.actor.roomId === this.viewed ? this.actor.x : WORLD_W / 2;
        targetX = this.clampCam(focus - visible / 2);
      }
      this.camX = this.camSnap || this.reduced ? targetX : damp(this.camX, targetX, 4, dt);
    }
    this.camSnap = false;
    this.camera.position.set(-this.camX * this.scale, this.offsetY);
  }

  private update(ticker: Ticker): void {
    if (this.destroyed) return;
    const dt = Math.min(0.1, ticker.deltaMS / 1000);
    const t = performance.now() / 1000;
    const nowMs = Date.now();

    if (!this.manualClock && this.actor) this.applyClock(this.currentPhase(), localHour());

    const actor = this.actor;
    if (actor) {
      const before = actor.roomId;
      actor.update({ nowMs, t, dt, reduced: this.reduced });
      if (actor.roomId !== before || actor.root.parent === null) this.attachActor(actor.roomId);
      // Le personnage change de pièce : la vue « suivre » l'accompagne.
      if (this.target === 'follow' && actor.roomId !== this.viewed) this.showRoom(actor.roomId, true);
    }

    if (this.fade) {
      const k = this.reduced ? 1 : (performance.now() - this.fade.start) / (FADE_SEC * 1000);
      const next = this.rooms.get(this.viewed);
      if (next) next.root.alpha = Math.min(1, k);
      if (k >= 1) {
        if (this.fade.from !== next) this.fade.from.root.visible = false;
        this.fade = null;
      }
    }

    const art = this.artState(nowMs);
    // Parallaxe : le paysage des fenêtres suit à moitié la caméra et glisse un peu avec le personnage.
    const camCenter = this.camX + this.visibleWorldWidth() / 2 - WORLD_W / 2;
    const actorDrift = actor && actor.roomId === this.viewed ? (actor.x - WORLD_W / 2) * 0.04 : 0;
    const target = this.reduced ? 0 : camCenter * 0.35 + actorDrift;
    this.parallax = damp(this.parallax, target, 2.5, dt);
    for (const room of this.rooms.values()) {
      if (room.root.visible) {
        room.setParallax(this.parallax);
        room.update(t, dt, this.reduced, art);
      }
    }
    this.updateCamera(dt);
    this.syncA11y();
  }

  /** Recale les boutons accessibles sur les éléments visibles de la pièce affichée. */
  private syncA11y(): void {
    const room = this.rooms.get(this.viewed);
    if (!room) return;
    const toScreen = (r: { x: number; y: number; w: number; h: number }) => ({
      x: (r.x - this.camX) * this.scale,
      y: r.y * this.scale + this.offsetY,
      w: r.w * this.scale,
      h: r.h * this.scale,
    });
    const targets: A11yTarget[] = [];
    const actor = this.actor;
    if (actor && actor.roomId === this.viewed && !this.decor.enabled) {
      targets.push({ key: 'character', label: actor.label, ...toScreen(actor.worldRect()), activate: () => this.handleCharacterTap() });
    }
    for (const t of room.a11yTargets()) {
      const item = t.item;
      const slotId = t.slotId;
      targets.push({
        key: t.key,
        label: t.label,
        ...toScreen(t.rect),
        activate: () => {
          if (item) this.options.onObjectTap?.(item.id, item.anchorGlobal());
          else if (slotId) this.options.onSlotTap?.(room.id, slotId);
        },
      });
    }
    const visible = targets.filter((t) => t.x + t.w > 0 && t.x < this.viewW && t.y + t.h > 0 && t.y < this.viewH);
    visible.sort((a, b) => a.x - b.x);
    this.a11y.sync(visible);
  }

  private currentPhase(): DayPhase {
    return this.actor ? this.actor.dayPhase : 'afternoon';
  }
}

function localHour(): number {
  const d = new Date();
  return d.getHours() + d.getMinutes() / 60;
}
