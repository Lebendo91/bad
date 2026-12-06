import type { Appearance, Expression } from '@kokoro/shared';
import { Container, Graphics, Rectangle } from 'pixi.js';
import { INK } from '../constants';
import { clamp } from '../util/math';
import { buildAccessory } from './accessories';
import { drawArm, drawHand, drawLeg, drawSkull, drawTorso } from './body';
import { FaceView } from './face';
import { handPosition, RIG } from './geometry';
import { HAIR_STYLES } from './hair';
import { type RigPalette, rigPalette } from './palette';
import { buildProp, type PropView } from './props';
import type { CharacterRig, Pose } from './types';

interface Limb {
  root: Container;
  limb: Graphics;
  hand: Graphics | null;
}

/** Distance verticale entre le cou et le centre de la tête. */
const HEAD_OFFSET = RIG.headY - RIG.neckY;

/**
 * Personnage chibi vectoriel. Les formes sont construites une fois par apparence ;
 * chaque image ne modifie que des transformations de conteneurs.
 */
export class ChibiRig implements CharacterRig {
  readonly view = new Container({ label: 'chibi' });
  readonly headTop = new Container({ label: 'head-top' });

  private readonly shadow = new Graphics();
  private readonly body = new Container();
  private readonly legL: Limb = { root: new Container(), limb: new Graphics(), hand: null };
  private readonly legR: Limb = { root: new Container(), limb: new Graphics(), hand: null };
  private readonly upper = new Container();
  private readonly torso = new Graphics();
  private readonly head = new Container();
  private readonly skullGroup = new Container();
  private readonly hairBack = new Graphics();
  private readonly accBack = new Container();
  private readonly skull = new Graphics();
  private readonly hairFront = new Graphics();
  private readonly accFront = new Container();
  private readonly face = new FaceView();
  private readonly propsLayer = new Container();
  private readonly groundProps = new Container();
  private readonly armL: Limb = { root: new Container(), limb: new Graphics(), hand: new Graphics() };
  private readonly armR: Limb = { root: new Container(), limb: new Graphics(), hand: new Graphics() };

  private readonly props = new Map<string, PropView>();
  private palette: RigPalette | null = null;
  private appearanceKey = '';
  private expression: Expression = 'neutral';
  private itemId: string | null = null;
  private itemPalette: [number, number] | null = null;
  private reduced = false;

  constructor(appearance: Appearance, expression: Expression = 'neutral') {
    this.expression = expression;
    for (const leg of [this.legL, this.legR]) leg.root.addChild(leg.limb);
    for (const arm of [this.armL, this.armR]) {
      arm.root.addChild(arm.limb);
      if (arm.hand) arm.root.addChild(arm.hand);
    }
    this.legL.root.position.set(-RIG.hipX, RIG.hipY);
    this.legR.root.position.set(RIG.hipX, RIG.hipY);
    this.armL.root.position.set(-RIG.shoulderX, RIG.shoulderY);
    this.armR.root.position.set(RIG.shoulderX, RIG.shoulderY);

    this.upper.pivot.set(0, RIG.hipY);
    this.upper.position.set(0, RIG.hipY);
    this.torso.pivot.set(0, RIG.hipY);
    this.torso.position.set(0, RIG.hipY);
    this.head.position.set(0, RIG.neckY);
    this.skullGroup.position.set(0, HEAD_OFFSET);
    this.headTop.position.set(0, -108);

    this.skullGroup.addChild(this.hairBack, this.accBack, this.skull, this.face.under, this.hairFront, this.face.over, this.accFront, this.headTop);
    this.head.addChild(this.skullGroup);
    this.upper.addChild(this.torso, this.head, this.propsLayer, this.armL.root, this.armR.root);
    this.body.addChild(this.legL.root, this.legR.root, this.upper, this.groundProps);
    this.view.addChild(this.shadow, this.body);
    this.setAppearance(appearance);
  }

  setAppearance(appearance: Appearance): void {
    const key = JSON.stringify(appearance);
    if (key === this.appearanceKey) return;
    this.appearanceKey = key;
    const p = rigPalette(appearance);
    this.palette = p;

    this.shadow.clear().ellipse(0, 0, 54, 10).fill({ color: INK, alpha: 0.13 });
    for (const leg of [this.legL, this.legR]) drawLeg(leg.limb.clear(), p);
    const outfit = appearance.outfitStyle ?? 'dress';
    drawTorso(this.torso.clear(), p, outfit);
    for (const arm of [this.armL, this.armR]) {
      drawArm(arm.limb.clear(), p, outfit);
      if (arm.hand) drawHand(arm.hand.clear(), p);
    }
    drawSkull(this.skull.clear(), p);
    const hair = HAIR_STYLES[appearance.hairStyle] ?? HAIR_STYLES.bob;
    hair.back(this.hairBack.clear(), p);
    hair.front(this.hairFront.clear(), p);

    for (const c of [...this.accBack.removeChildren(), ...this.accFront.removeChildren()]) c.destroy();
    const acc = buildAccessory(appearance.accessory, p);
    if (acc.back) this.accBack.addChild(acc.back);
    if (acc.front) this.accFront.addChild(acc.front);
    this.face.build(this.expression, p);
  }

  setExpression(expression: Expression): void {
    if (expression === this.expression) return;
    this.expression = expression;
    if (this.palette) this.face.build(expression, this.palette);
  }

  /** Objet utilisé par l'activité : détermine la couleur des accessoires tenus. */
  setItem(itemId: string | null, palette: [number, number] | null): void {
    if (itemId === this.itemId && palette?.[0] === this.itemPalette?.[0]) return;
    this.itemId = itemId;
    this.itemPalette = palette;
    for (const prop of this.props.values()) prop.view.destroy({ children: true });
    this.props.clear();
  }

  setItemPalette(palette: [number, number] | null): void {
    this.setItem(this.itemId, palette);
  }

  setReducedMotion(reduced: boolean): void {
    this.reduced = reduced;
  }

  /** Zone cliquable approximative, en coordonnées de `view`. */
  hitArea(pose: Pose): Rectangle {
    if (pose.posture === 'lie') return new Rectangle(-108, -150, 176, 162);
    const drop = pose.posture === 'sitFloor' ? RIG.sitDrop : 0;
    return new Rectangle(-80, -RIG.height - 8 + drop, 160, RIG.height + 8);
  }

  applyPose(pose: Pose, timeSec: number, _dtSec: number): void {
    const lie = pose.posture === 'lie';
    const sitFloor = pose.posture === 'sitFloor';
    const seated = pose.posture === 'sitSeat' || pose.posture === 'slump';

    const baseY = lie ? -RIG.neckY : sitFloor ? RIG.sitDrop : 0;
    this.body.position.set(pose.x, baseY + pose.y);
    const sq = clamp(pose.squash, 0.8, 1.2);
    this.body.scale.set(1 + (1 - sq) * 0.6, sq);

    const legSpread = sitFloor ? 1.3 : seated ? 0.12 : 0;
    this.legL.root.visible = !lie;
    this.legR.root.visible = !lie;
    this.legL.root.rotation = pose.legL + legSpread;
    this.legR.root.rotation = pose.legR - legSpread;
    this.legL.root.y = RIG.hipY - pose.legLiftL;
    this.legR.root.y = RIG.hipY - pose.legLiftR;
    const legScale = sitFloor ? 0.9 : seated ? 0.86 : 1;
    this.legL.root.scale.set(1, legScale);
    this.legR.root.scale.set(1, legScale);

    this.upper.rotation = lie ? 0 : pose.lean;
    this.torso.visible = !lie;
    this.torso.scale.set(1, pose.breathe);
    this.head.rotation = pose.headTilt;
    this.head.y = RIG.neckY + pose.headY + (1 - pose.breathe) * 30;

    const turn = clamp(pose.turn, -1, 1);
    this.face.under.x = turn * 9;
    this.face.over.x = turn * 9;
    this.hairFront.x = turn * 3;
    this.accFront.x = turn * 4;
    this.hairBack.x = -turn * 3;

    this.applyArm(this.armL, pose.armL, pose.armStretchL, !lie);
    this.applyArm(this.armR, pose.armR, pose.armStretchR, !lie);

    const jump = clamp(-pose.y / 90, 0, 0.55);
    this.shadow.visible = !lie && !seated;
    this.shadow.position.set(pose.x, 0);
    this.shadow.scale.set((sitFloor ? 1.25 : 1) * (1 - jump), 1 - jump);
    this.shadow.alpha = 1 - jump;

    this.applyProps(pose, timeSec);
    this.face.update(timeSec, pose, this.reduced);
  }

  destroy(): void {
    for (const prop of this.props.values()) prop.view.destroy({ children: true });
    this.props.clear();
    this.view.destroy({ children: true });
  }

  private applyArm(arm: Limb, rot: number, stretch: number, visible: boolean): void {
    arm.root.visible = visible;
    arm.root.rotation = rot;
    const s = clamp(stretch, 0.4, 1.2);
    arm.limb.scale.set(1, s);
    if (arm.hand) arm.hand.y = RIG.armLength * s;
  }

  private applyProps(pose: Pose, timeSec: number): void {
    for (const prop of this.props.values()) prop.view.visible = false;
    if (pose.posture === 'lie') return;
    for (const placement of pose.props) {
      let prop = this.props.get(placement.key);
      if (!prop) {
        prop = buildProp(placement.key, this.itemId, this.itemPalette);
        this.props.set(placement.key, prop);
      }
      const parent = placement.attach === 'ground' ? this.groundProps : this.propsLayer;
      if (prop.view.parent !== parent) parent.addChild(prop.view);
      let ax = 0;
      let ay = 0;
      if (placement.attach === 'handL') ({ x: ax, y: ay } = handPosition(-1, pose.armL, pose.armStretchL));
      else if (placement.attach === 'handR') ({ x: ax, y: ay } = handPosition(1, pose.armR, pose.armStretchR));
      else if (placement.attach === 'chest') {
        ax = 0;
        ay = -86;
      }
      prop.view.visible = true;
      prop.view.position.set(ax + (placement.x ?? 0), ay + (placement.y ?? 0));
      prop.view.rotation = placement.rot ?? 0;
      prop.view.scale.set(placement.scale ?? 1);
      prop.update?.(timeSec, placement.phase ?? 0, this.reduced);
    }
  }
}
