import { type AnimationKey, type CharacterView, type DayPhase, type Expression, type PositionSample, positionAt, type RoomId } from '@kokoro/shared';
import { Container, type FederatedPointerEvent, Point, Rectangle } from 'pixi.js';
import { blendPose } from '../animations/clip';
import { clipFor } from '../animations/clips';
import { FLOOR_Y, WORLD_W } from '../constants';
import { CharacterEffects } from '../effects/CharacterEffects';
import type { ItemView } from '../items/ItemView';
import { itemPalette } from '../items/registry';
import { ChibiRig } from '../rig/ChibiRig';
import type { ClipContext, EffectKey, Pose } from '../rig/types';
import { damp } from '../util/math';

const BLEND_SEC = 0.22;
/** Objets que le personnage tient en main pendant l'activité (dessinés comme accessoires du rig). */
const HANDHELD = new Set(['picture_book', 'manga_volume', 'star_atlas', 'cookbook', 'ball', 'ukulele', 'plush_bunny', 'kite']);
const DEFAULT_REACTION_MS = 2200;

interface Reaction {
  animation: AnimationKey;
  expression: Expression;
  until: number;
}

/** Résolution d'un objet d'activité : son identifiant catalogue et, s'il est visible, sa vue. */
export interface ObjectLookup {
  itemId: string;
  view: ItemView | null;
}

export interface ActorFrame {
  /** Horloge locale (ms, `Date.now()`), corrigée ensuite du décalage serveur. */
  nowMs: number;
  /** Temps d'animation en secondes. */
  t: number;
  dt: number;
  reduced: boolean;
}

/**
 * Le personnage placé dans le monde. Tout ce qu'il affiche découle de l'état reçu
 * (activité, trajet, humeur) et des surcouches temporaires (réaction, parole, réflexion).
 */
export class CharacterActor {
  readonly root = new Container({ label: 'character' });
  readonly effects = new CharacterEffects();
  readonly rig: ChibiRig;
  private character: CharacterView;
  private clockOffset = 0;
  private reaction: Reaction | null = null;
  private talking = false;
  private thinking = false;
  private animKey: AnimationKey = 'idle';
  private animStart = 0;
  private blendFrom: Pose | null = null;
  private blendStart = 0;
  private lastPose: Pose | null = null;
  private sample: PositionSample;
  private occupied: ItemView | null = null;
  private held: ItemView | null = null;
  private facing: 1 | -1 = 1;
  private posX = WORLD_W / 2;
  private posY = FLOOR_Y;
  private hasPosition = false;
  private hitKey = '';

  constructor(
    character: CharacterView,
    private readonly lookup: (objectId: string) => ObjectLookup | null,
    onTap: () => void,
  ) {
    this.character = character;
    this.rig = new ChibiRig(character.appearance, character.mood.expression);
    this.root.addChild(this.rig.view);
    this.root.eventMode = 'static';
    this.root.cursor = 'pointer';
    this.root.on('pointertap', (e: FederatedPointerEvent) => {
      e.stopPropagation();
      onTap();
    });
    this.syncClock(character);
    this.sample = positionAt(character.activity, this.now(Date.now()));
  }

  get roomId(): RoomId {
    return this.sample.roomId;
  }

  get dayPhase(): DayPhase {
    return this.character.dayPhase;
  }

  /** Abscisse du personnage dans la pièce (unités du monde). */
  get x(): number {
    return this.posX;
  }

  setCharacter(character: CharacterView): void {
    this.character = character;
    this.syncClock(character);
    this.rig.setAppearance(character.appearance);
    this.sample = positionAt(character.activity, this.now(Date.now()));
  }

  playReaction(animation: AnimationKey, expression: Expression, durationMs: number | undefined, nowMs: number): void {
    const ms = durationMs && durationMs > 0 ? durationMs : DEFAULT_REACTION_MS;
    this.reaction = { animation, expression, until: nowMs + ms };
  }

  setTalking(talking: boolean): void {
    this.talking = talking;
  }

  setThinking(thinking: boolean): void {
    this.thinking = thinking;
  }

  setReducedMotion(reduced: boolean): void {
    this.rig.setReducedMotion(reduced);
  }

  /** Zone cliquable du personnage, en coordonnées de la pièce. */
  worldRect(): { x: number; y: number; w: number; h: number } {
    const r = this.root.hitArea instanceof Rectangle ? this.root.hitArea : new Rectangle(-80, -290, 160, 290);
    return { x: this.posX + r.x, y: this.posY + r.y, w: r.width, h: r.height };
  }

  /** Nom accessible : prénom et activité en cours. */
  get label(): string {
    const name = this.character.name ?? 'Ton compagnon';
    return `${name}, ${this.character.activity.label}`;
  }

  /** Sommet de la tête, en coordonnées globales (pixels CSS du canevas). */
  headTopGlobal(): { x: number; y: number } {
    const p = this.rig.headTop.getGlobalPosition(new Point(), false);
    return { x: p.x, y: p.y };
  }

  update(frame: ActorFrame): void {
    const now = this.now(frame.nowMs);
    const activity = this.character.activity;
    this.sample = positionAt(activity, now);
    if (this.reaction && frame.nowMs >= this.reaction.until) this.reaction = null;

    const travel = activity.travel;
    const beforeDeparture = travel !== null && now < Date.parse(travel.departAt);
    const object = !this.sample.moving && !beforeDeparture && activity.objectId ? this.lookup(activity.objectId) : null;

    // Animation affichée : trajet > réaction > parole/réflexion > activité.
    let key: AnimationKey;
    if (this.sample.moving) key = this.sample.mode === 'run' ? 'run' : 'walk';
    else if (this.reaction) key = this.reaction.animation;
    else if (beforeDeparture) key = 'idle';
    else key = activity.animation;
    if (!this.sample.moving && !this.reaction && key === 'idle') {
      if (this.thinking) key = 'think';
      else if (this.talking) key = 'talk';
    }
    if (key !== this.animKey) {
      this.blendFrom = this.lastPose;
      this.blendStart = frame.t;
      this.animKey = key;
      this.animStart = frame.t;
    }

    const itemId = object?.itemId ?? null;
    const seat = itemId === 'bed' ? 'bed' : itemId === 'sofa' ? 'sofa' : null;
    const palette = itemId ? itemPalette(itemId) : null;
    this.rig.setItem(itemId, palette);
    const ctx: ClipContext = {
      reduced: frame.reduced,
      activityKind: this.sample.moving || beforeDeparture ? null : activity.kind,
      itemId,
      seat,
      itemPalette: palette,
    };
    let pose = clipFor(key).pose(frame.t - this.animStart, ctx);
    const asleep = key === 'sleep';
    if (this.talking && !asleep && pose.mouth === 'auto') pose = { ...pose, mouth: 'talk' };
    if (this.thinking && !asleep && !pose.effects.includes('thinkBubble')) {
      pose = { ...pose, effects: [...pose.effects, 'thinkBubble' satisfies EffectKey] };
    }
    if (this.blendFrom) {
      const k = (frame.t - this.blendStart) / BLEND_SEC;
      if (k >= 1) this.blendFrom = null;
      else pose = blendPose(this.blendFrom, pose, k);
    }
    this.lastPose = pose;

    // Expression : réaction > sommeil > humeur.
    const expression: Expression = this.reaction?.expression ?? (asleep && pose.eyes === 'closed' ? 'asleep' : this.character.mood.expression);
    this.rig.setExpression(expression);

    // Placement : ancres du mobilier pour se coucher ou s'asseoir, sol sinon.
    let tx = this.sample.x * WORLD_W;
    let ty = FLOOR_Y;
    const view = object?.view ?? null;
    if (pose.posture === 'lie' && view) {
      const a = view.anchor('sleep');
      if (a) ({ x: tx, y: ty } = a);
    } else if ((pose.posture === 'sitSeat' || pose.posture === 'slump') && view) {
      const a = view.anchor('seat');
      if (a) ({ x: tx, y: ty } = a);
    }
    if (!this.hasPosition || this.sample.moving || frame.reduced) {
      this.posX = tx;
      this.posY = ty;
      this.hasPosition = true;
    } else {
      // Glissement doux vers l'ancre (passage debout → assis sur le canapé).
      this.posX = damp(this.posX, tx, 14, frame.dt);
      this.posY = damp(this.posY, ty, 14, frame.dt);
    }
    this.root.position.set(this.posX, this.posY);

    // Orientation : sens de marche, puis vers l'objet utilisé une fois arrivé.
    if (this.sample.moving || beforeDeparture) this.facing = this.sample.facing;
    else if (pose.posture === 'lie' || pose.posture === 'sitSeat' || pose.posture === 'slump') this.facing = 1;
    else {
      if (travel) this.facing = positionAt(activity, Date.parse(travel.arriveAt) - 1).facing;
      if (view) {
        const dx = view.container.x - this.posX;
        if (Math.abs(dx) > 30) this.facing = dx > 0 ? 1 : -1;
      }
    }
    this.rig.view.scale.x = this.facing;
    this.rig.applyPose(pose, frame.t, frame.dt);

    const lying = pose.posture === 'lie' && view !== null && seat === 'bed';
    const occupied = lying ? view : null;
    if (occupied !== this.occupied) {
      this.occupied?.setOccupied(false);
      occupied?.setOccupied(true);
      this.occupied = occupied;
    }

    const usingItem = view !== null && itemId !== null && HANDHELD.has(itemId) && key === activity.animation;
    const held = usingItem ? view : null;
    if (held !== this.held) {
      this.held?.setInUse(false);
      held?.setInUse(true);
      this.held = held;
    }

    const hk = `${pose.posture}:${this.facing}`;
    if (hk !== this.hitKey) {
      this.hitKey = hk;
      const r = this.rig.hitArea(pose);
      this.root.hitArea = this.facing > 0 ? r : new Rectangle(-r.x - r.width, r.y, r.width, r.height);
    }

    this.effects.setActive(pose.effects, frame.t);
    const parent = this.effects.view.parent;
    if (parent) {
      this.effects.view.position.set(this.posX, this.posY);
      const head = this.effects.view.toLocal(new Point(0, 0), this.rig.headTop);
      this.effects.update(frame.t, { x: head.x, y: head.y }, this.facing, frame.reduced);
    }
  }

  destroy(): void {
    this.occupied?.setOccupied(false);
    this.occupied = null;
    this.held?.setInUse(false);
    this.held = null;
    this.effects.destroy();
    this.rig.destroy();
    this.root.destroy({ children: true });
  }

  private syncClock(character: CharacterView): void {
    const server = Date.parse(character.serverTime);
    if (Number.isFinite(server)) this.clockOffset = server - Date.now();
  }

  private now(localMs: number): number {
    return localMs + this.clockOffset;
  }
}
