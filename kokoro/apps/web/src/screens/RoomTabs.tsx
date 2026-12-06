import { ROOM_LIST, type RoomId } from '@kokoro/shared';
import { useApp } from '../lib/store.ts';
import { useWorldUi } from '../lib/worldUi.ts';
import { ROOM_ICONS } from '../ui/items.ts';

/**
 * Petite indication de la pièce regardée, avec les pièces voisines de chaque côté (comme les
 * portes de la scène, que l'on peut aussi toucher). Revenir à la pièce du personnage reprend
 * son suivi.
 */
export function RoomTabs() {
  const characterRoom = useApp((s) => s.character?.activity.roomId);
  const name = useApp((s) => s.character?.name ?? '');
  const target = useWorldUi((s) => s.target);
  const viewed = useWorldUi((s) => s.viewed);
  const showRoom = useWorldUi((s) => s.showRoom);

  const index = ROOM_LIST.findIndex((r) => r.id === viewed);
  const room = ROOM_LIST[index];
  const go = (id: RoomId) => showRoom(id === characterRoom ? 'follow' : id);
  const side = (offset: -1 | 1) => {
    const next = ROOM_LIST[index + offset];
    if (!next) return <span className="size-9" aria-hidden />;
    return (
      <button
        type="button"
        onClick={() => go(next.id)}
        aria-label={`Aller voir : ${next.name}${next.id === characterRoom ? ` (${name} y est)` : ''}`}
        title={next.name}
        className="relative grid size-9 place-items-center rounded-full text-lg text-ink-soft transition hover:bg-white focus-visible:outline-2 focus-visible:outline-rose-400"
      >
        <span aria-hidden>{offset < 0 ? '‹' : '›'}</span>
        {next.id === characterRoom && <span aria-hidden className="absolute top-1 right-1 size-2 rounded-full bg-peach-300" />}
      </button>
    );
  };

  if (!room) return null;
  return (
    <nav aria-label="Pièces" className="flex items-center gap-0.5 rounded-full bg-white/70 p-0.5 shadow-soft backdrop-blur">
      {side(-1)}
      <p className="flex min-w-28 items-center justify-center gap-1.5 px-1 text-sm font-extrabold text-ink" aria-live="polite">
        <span aria-hidden>{ROOM_ICONS[room.id]}</span>
        {room.name}
        {room.id === characterRoom && <span className="sr-only"> ({name} est ici)</span>}
      </p>
      {side(1)}
      {target !== 'follow' && (
        <button
          type="button"
          onClick={() => showRoom('follow')}
          aria-label={`Suivre ${name}`}
          title={`Suivre ${name}`}
          className="min-h-9 rounded-full px-3 text-sm font-bold text-rose-500 hover:bg-rose-50 focus-visible:outline-2 focus-visible:outline-rose-400"
        >
          <span aria-hidden>📍</span> {name}
        </button>
      )}
    </nav>
  );
}
