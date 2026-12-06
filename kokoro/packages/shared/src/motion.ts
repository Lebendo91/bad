import { ROOMS } from './catalog/rooms.ts';
import type { ActivityView, RoomId } from './types.ts';

/** Vitesse en « largeurs de pièce » par seconde. */
export const WALK_SPEED = 0.09;
export const RUN_SPEED = 0.2;
/** Marge au bord de la pièce où se trouvent les portes. */
export const DOOR_X = { left: -0.04, right: 1.04 } as const;

export interface TravelPlan {
  /** Distance totale en largeurs de pièce. */
  distance: number;
  durationMs: number;
}

/** Calcule la distance parcourue entre deux points de la maison (pièces alignées). */
export function travelDistance(fromRoom: RoomId, fromX: number, toRoom: RoomId, toX: number): number {
  if (fromRoom === toRoom) return Math.abs(toX - fromX);
  const goingRight = ROOMS[toRoom].order > ROOMS[fromRoom].order;
  const hops = Math.abs(ROOMS[toRoom].order - ROOMS[fromRoom].order);
  const exitX = goingRight ? DOOR_X.right : DOOR_X.left;
  const entryX = goingRight ? DOOR_X.left : DOOR_X.right;
  return Math.abs(exitX - fromX) + (hops - 1) * 1.08 + Math.abs(toX - entryX);
}

export function planTravel(fromRoom: RoomId, fromX: number, toRoom: RoomId, toX: number, mode: 'walk' | 'run'): TravelPlan {
  const distance = travelDistance(fromRoom, fromX, toRoom, toX);
  const speed = mode === 'run' ? RUN_SPEED : WALK_SPEED;
  return { distance, durationMs: Math.round((distance / speed) * 1000) };
}

export interface PositionSample {
  roomId: RoomId;
  x: number;
  moving: boolean;
  mode: 'walk' | 'run' | null;
  /** 1 = regarde vers la droite, -1 = vers la gauche. */
  facing: 1 | -1;
}

/**
 * Position du personnage à l'instant `nowMs` pendant une activité.
 * Le trajet est découpé en segments (pièce de départ → pièces traversées → pièce d'arrivée)
 * et la position est interpolée à vitesse constante.
 */
export function positionAt(activity: Pick<ActivityView, 'roomId' | 'x' | 'travel'>, nowMs: number): PositionSample {
  const travel = activity.travel;
  if (!travel) return { roomId: activity.roomId, x: activity.x, moving: false, mode: null, facing: 1 };
  const depart = Date.parse(travel.departAt);
  const arrive = Date.parse(travel.arriveAt);
  if (nowMs >= arrive || arrive <= depart) {
    return { roomId: activity.roomId, x: activity.x, moving: false, mode: null, facing: 1 };
  }
  if (nowMs <= depart) {
    const facing = directionTo(travel.fromRoom, travel.fromX, activity.roomId, activity.x);
    return { roomId: travel.fromRoom, x: travel.fromX, moving: false, mode: null, facing };
  }
  const segments = buildSegments(travel.fromRoom, travel.fromX, activity.roomId, activity.x);
  const total = segments.reduce((sum, s) => sum + Math.abs(s.toX - s.fromX), 0);
  let remaining = ((nowMs - depart) / (arrive - depart)) * total;
  for (const seg of segments) {
    const len = Math.abs(seg.toX - seg.fromX);
    if (remaining <= len || seg === segments[segments.length - 1]) {
      const t = len === 0 ? 1 : Math.min(1, remaining / len);
      const x = seg.fromX + (seg.toX - seg.fromX) * t;
      return { roomId: seg.roomId, x, moving: true, mode: travel.mode, facing: seg.toX >= seg.fromX ? 1 : -1 };
    }
    remaining -= len;
  }
  return { roomId: activity.roomId, x: activity.x, moving: false, mode: null, facing: 1 };
}

function directionTo(fromRoom: RoomId, fromX: number, toRoom: RoomId, toX: number): 1 | -1 {
  if (fromRoom === toRoom) return toX >= fromX ? 1 : -1;
  return ROOMS[toRoom].order > ROOMS[fromRoom].order ? 1 : -1;
}

interface Segment {
  roomId: RoomId;
  fromX: number;
  toX: number;
}

function buildSegments(fromRoom: RoomId, fromX: number, toRoom: RoomId, toX: number): Segment[] {
  if (fromRoom === toRoom) return [{ roomId: fromRoom, fromX, toX }];
  const step = ROOMS[toRoom].order > ROOMS[fromRoom].order ? 1 : -1;
  const exitX = step > 0 ? DOOR_X.right : DOOR_X.left;
  const entryX = step > 0 ? DOOR_X.left : DOOR_X.right;
  // `order` n'est pas un indice de tableau (l'atelier est à -1) : on cherche la pièce par son rang.
  const byOrder = new Map(Object.values(ROOMS).map((r) => [r.order, r]));
  const segments: Segment[] = [{ roomId: fromRoom, fromX, toX: exitX }];
  for (let o = ROOMS[fromRoom].order + step; o !== ROOMS[toRoom].order; o += step) {
    const room = byOrder.get(o);
    if (room) segments.push({ roomId: room.id, fromX: entryX, toX: exitX });
  }
  segments.push({ roomId: toRoom, fromX: entryX, toX });
  return segments;
}
