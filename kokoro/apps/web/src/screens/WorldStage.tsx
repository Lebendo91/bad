import { ITEMS, ROOMS, type RoomId } from '@kokoro/shared';
import { AnimatePresence, motion } from 'motion/react';
import { useEffect, useRef, useState } from 'react';
import { api } from '../lib/api.ts';
import { useChat } from '../lib/chatStore.ts';
import { useApp } from '../lib/store.ts';
import { useAction } from '../lib/useAction.ts';
import { findObject, freeSlotsFor, useWorldUi } from '../lib/worldUi.ts';
import { itemIcon, proposalFor, ROOM_WITH_ARTICLE } from '../ui/items.ts';
import { Button } from '../ui/kit.tsx';
import { SpeechBubble } from '../ui/SpeechBubble.tsx';
import { WorldRenderer } from '../world/index.ts';

/** Heure locale (décimale) de l'utilisateur à l'instant du serveur : le ciel suit la simulation. */
function hourAt(serverTime: string, timeZone: string | undefined): number {
  const parts = new Intl.DateTimeFormat('fr-FR', { hour: 'numeric', minute: 'numeric', hourCycle: 'h23', timeZone }).formatToParts(new Date(serverTime));
  const read = (type: string) => Number(parts.find((p) => p.type === type)?.value ?? 0);
  return read('hour') + read('minute') / 60;
}

/** Marge pour que la bulle (jusqu'à 16rem de large) reste entièrement visible. */
const BUBBLE_HALF_WIDTH = 136;
const BUBBLE_MIN_TOP = 120;
/** Hauteur à prévoir au-dessus d'un objet pour y afficher sa fiche. */
const CARD_ROOM_ABOVE = 300;

/**
 * La scène : moteur de rendu Pixi (pièces, objets, personnage), bulle ancrée sur la tête, fiche
 * d'un objet touché, et gestes dans la scène (caresse, proposition avec un objet, décoration).
 * Si le navigateur ne peut pas afficher la scène (pas de WebGL), une ligne de texte la remplace.
 */
export function WorldStage() {
  const hostRef = useRef<HTMLDivElement>(null);
  const anchorRef = useRef<HTMLDivElement>(null);
  const [renderer, setRenderer] = useState<WorldRenderer | null>(null);
  const [failed, setFailed] = useState(false);
  const [elsewhere, setElsewhere] = useState<RoomId | null>(null);

  const character = useApp((s) => s.character);
  const world = useApp((s) => s.world);
  const loadWorld = useApp((s) => s.loadWorld);
  const bubble = useApp((s) => s.bubble);
  const reducedMotion = useApp((s) => s.user?.settings.reducedMotion ?? false);
  const timezone = useApp((s) => s.user?.settings.timezone);
  const sending = useChat((s) => s.sending);
  const draft = useChat((s) => s.draft);
  const target = useWorldUi((s) => s.target);
  const viewed = useWorldUi((s) => s.viewed);
  const decorMode = useWorldUi((s) => s.decorMode);
  const selection = useWorldUi((s) => s.selection);
  const inspected = useWorldUi((s) => s.inspected);
  const { busy, error, setError, run } = useAction();

  // Les rappels du moteur lisent toujours la version la plus récente de ces gestes.
  const handlers = useRef({
    objectTap: (_objectId: string, _anchor: { x: number; y: number }) => {},
    characterTap: () => {},
    slotTap: (_roomId: RoomId, _slotId: string) => {},
  });
  handlers.current = {
    objectTap(objectId, anchor) {
      const ui = useWorldUi.getState();
      if (!ui.decorMode) {
        ui.inspect({ objectId, ...anchor });
        return;
      }
      const object = findObject(useApp.getState().world, objectId);
      if (object && ITEMS[object.itemId]?.fixed) setError(`${ITEMS[object.itemId]?.name} ne se déplace pas.`);
      else ui.select({ kind: 'object', objectId });
    },
    characterTap() {
      if (useWorldUi.getState().decorMode || busy) return;
      void run(() => api.pat());
    },
    slotTap(roomId, slotId) {
      const { selection: current, select } = useWorldUi.getState();
      if (!current) {
        setError("Choisis d'abord un objet à poser ou à déplacer.");
        return;
      }
      void run(() => (current.kind === 'item' ? api.place(current.itemId, roomId, slotId) : api.move(current.objectId, roomId, slotId))).then((ok) => {
        if (ok) select(null);
      });
    },
  };

  useEffect(() => {
    const host = hostRef.current;
    if (!host) return;
    let disposed = false;
    let instance: WorldRenderer | null = null;
    WorldRenderer.create({
      container: host,
      reducedMotion: useApp.getState().user?.settings.reducedMotion ?? false,
      onObjectTap: (objectId, anchor) => handlers.current.objectTap(objectId, anchor),
      onCharacterTap: () => handlers.current.characterTap(),
      onSlotTap: (roomId, slotId) => handlers.current.slotTap(roomId, slotId),
      onViewedRoomChange: (room) => useWorldUi.getState().setViewed(room),
      // Franchir une porte : on regarde la pièce voisine ; revenir là où est le personnage reprend son suivi.
      onDoorTap: (room) => useWorldUi.getState().showRoom(room === useApp.getState().character?.activity.roomId ? 'follow' : room),
    })
      .then((created) => {
        if (disposed) created.destroy();
        else {
          instance = created;
          setRenderer(created);
        }
      })
      .catch(() => {
        if (!disposed) setFailed(true);
      });
    return () => {
      disposed = true;
      instance?.destroy();
      useWorldUi.getState().reset();
    };
  }, []);

  useEffect(() => {
    if (!world) void loadWorld().catch(() => setFailed(true));
  }, [world, loadWorld]);

  // L'ordre compte : le monde (objets) avant le personnage qui s'en sert.
  useEffect(() => {
    if (renderer && world) renderer.setWorld(world);
  }, [renderer, world]);

  useEffect(() => {
    if (!renderer || !world || !character) return;
    renderer.setCharacter(character);
    renderer.setClock(character.dayPhase, hourAt(character.serverTime, timezone));
  }, [renderer, world, character, timezone]);

  useEffect(() => renderer?.setReducedMotion(reducedMotion), [renderer, reducedMotion]);
  useEffect(() => renderer?.setViewedRoom(target), [renderer, target]);

  useEffect(() => {
    if (!renderer) return;
    let slots: string[] | undefined;
    if (decorMode && world && selection) {
      const itemId = selection.kind === 'item' ? selection.itemId : findObject(world, selection.objectId)?.itemId;
      slots = itemId ? freeSlotsFor(world, viewed, itemId, selection.kind === 'object' ? selection.objectId : undefined) : [];
    }
    renderer.setDecorMode(decorMode, decorMode ? (slots ?? []) : undefined);
  }, [renderer, decorMode, selection, world, viewed]);

  const streaming = Boolean(bubble?.streaming);
  useEffect(() => {
    renderer?.setThinking(sending && !draft);
    renderer?.setTalking(Boolean(draft) || streaming);
  }, [renderer, sending, draft, streaming]);

  // Une réaction (joie, surprise…) se joue une fois, quand la réplique est complète.
  const bubbleKey = bubble?.key;
  const reaction = bubble && !bubble.streaming && bubble.reaction ? { animation: bubble.reaction, expression: bubble.expression } : null;
  const reactionRef = useRef(reaction);
  reactionRef.current = reaction;
  useEffect(() => {
    const r = reactionRef.current;
    if (renderer && bubbleKey !== undefined && r && !streaming) renderer.playReaction(r.animation, r.expression);
  }, [renderer, bubbleKey, streaming]);

  // La bulle suit la tête du personnage (sans repasser par React à chaque image).
  const hasBubble = bubble !== null;
  useEffect(() => {
    if (!renderer || !hasBubble) return;
    let frame = 0;
    const follow = () => {
      const host = hostRef.current;
      const anchor = anchorRef.current;
      if (host && anchor) {
        const head = renderer.getCharacterAnchor();
        const width = host.clientWidth;
        const margin = Math.min(BUBBLE_HALF_WIDTH, width / 2);
        const x = Math.min(width - margin, Math.max(margin, head ? head.x : width / 2));
        const y = Math.max(BUBBLE_MIN_TOP, head ? head.y : host.clientHeight * 0.35);
        anchor.style.transform = `translate(${x}px, ${y}px)`;
        const roomId = useApp.getState().character?.activity.roomId ?? null;
        setElsewhere(head ? null : roomId);
      }
      frame = requestAnimationFrame(follow);
    };
    frame = requestAnimationFrame(follow);
    return () => cancelAnimationFrame(frame);
  }, [renderer, hasBubble]);

  useEffect(() => {
    if (!error) return;
    const id = window.setTimeout(() => setError(null), 4500);
    return () => window.clearTimeout(id);
  }, [error, setError]);

  return (
    <div className="absolute inset-0">
      <div ref={hostRef} className="absolute inset-0" />
      {failed && character && (
        <p className="absolute inset-x-0 top-1/2 px-6 text-center text-lg font-bold text-ink-soft">
          {character.name} {character.activity.label} · {ROOMS[character.activity.roomId].name}
          <span className="mt-1 block text-sm font-normal">La scène ne peut pas s'afficher sur ce navigateur.</span>
        </p>
      )}
      <div ref={anchorRef} className={`absolute z-20 size-0 ${renderer ? 'top-0 left-0' : 'top-[40%] left-1/2'}`}>
        <SpeechBubble elsewhere={elsewhere ? ROOM_WITH_ARTICLE[elsewhere] : null} />
      </div>
      <AnimatePresence>
        {error && (
          <motion.p
            role="alert"
            initial={{ opacity: 0, y: -6 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0 }}
            className="absolute inset-x-0 top-1/3 z-20 mx-auto w-max max-w-[min(22rem,90%)] rounded-2xl bg-white px-4 py-2 text-center text-sm font-bold text-rose-500 shadow-float"
          >
            {error}
          </motion.p>
        )}
      </AnimatePresence>
      {inspected && !decorMode && <ObjectCard key={inspected.objectId} />}
    </div>
  );
}

/** Fiche d'un objet touché : ce qu'il est, et ce que le personnage pourrait en faire. */
function ObjectCard() {
  const inspected = useWorldUi((s) => s.inspected);
  const inspect = useWorldUi((s) => s.inspect);
  const world = useApp((s) => s.world);
  const name = useApp((s) => s.character?.name ?? '');
  const ref = useRef<HTMLDivElement>(null);
  const { busy, error, run } = useAction();

  useEffect(() => {
    const close = (event: PointerEvent | KeyboardEvent) => {
      if (event instanceof KeyboardEvent ? event.key === 'Escape' : !ref.current?.contains(event.target as Node)) inspect(null);
    };
    // Laisse passer le toucher qui vient d'ouvrir la fiche.
    const id = window.setTimeout(() => {
      window.addEventListener('pointerdown', close);
      window.addEventListener('keydown', close);
    });
    ref.current?.querySelector<HTMLElement>('button')?.focus();
    return () => {
      window.clearTimeout(id);
      window.removeEventListener('pointerdown', close);
      window.removeEventListener('keydown', close);
    };
  }, [inspect]);

  const object = inspected ? findObject(world, inspected.objectId) : undefined;
  const item = object ? ITEMS[object.itemId] : undefined;
  if (!inspected || !object || !item) return null;
  const depleted = object.usesLeft === 0;
  const proposals = [...new Set(item.affords)].flatMap((kind) => proposalFor(kind) ?? []);
  const above = inspected.y > CARD_ROOM_ABOVE;

  return (
    <motion.div
      ref={ref}
      role="dialog"
      aria-label={item.name}
      initial={{ opacity: 0, scale: 0.9, y: 6 }}
      animate={{ opacity: 1, scale: 1, y: 0 }}
      // Au-dessus de l'objet, sauf s'il est trop haut dans la scène (objet au mur) : alors en dessous.
      style={{ left: `clamp(9rem, ${inspected.x}px, calc(100% - 9rem))`, top: above ? inspected.y - 8 : inspected.y + 8, x: '-50%', y: above ? '-100%' : 0 }}
      className="absolute z-20 w-72 rounded-3xl bg-white/95 p-4 shadow-float backdrop-blur"
    >
      <div className="flex items-start justify-between gap-2">
        <h2 className="font-extrabold leading-tight">
          <span aria-hidden>{itemIcon(item.id)}</span> {item.name}
        </h2>
        <button type="button" onClick={() => inspect(null)} aria-label="Fermer" className="-mt-1 -mr-1 rounded-full px-2 text-ink-soft hover:bg-rose-50">
          ✕
        </button>
      </div>
      <p className="mt-1 text-sm text-ink-soft">{item.description}</p>
      <p className="mt-1 flex flex-wrap gap-1.5 text-xs font-bold">
        {object.gifted && <span className="rounded-full bg-rose-50 px-2 py-0.5 text-rose-500">Cadeau 💝</span>}
        {object.usesLeft !== null && <span className="rounded-full bg-cream-100 px-2 py-0.5">{depleted ? 'Terminé' : `Encore ${object.usesLeft} fois`}</span>}
      </p>
      {!depleted && proposals.length > 0 && (
        <div className="mt-3 flex flex-col gap-1.5">
          <p className="text-xs font-bold text-ink-soft">Proposer à {name} :</p>
          {proposals.map((p) => (
            <Button
              key={p.kind}
              variant="soft"
              disabled={busy}
              className="justify-start"
              onClick={() => void run(() => api.suggest(p.kind, object.id)).then((ok) => ok && inspect(null))}
            >
              <span aria-hidden>{p.icon}</span> {p.label}
            </Button>
          ))}
        </div>
      )}
      {error && (
        <p role="alert" className="mt-2 text-sm font-bold text-rose-500">
          {error}
        </p>
      )}
    </motion.div>
  );
}
