import { ROOM_LIST } from '@kokoro/shared';
import { useApp } from '../lib/store.ts';
import { useWorldUi } from '../lib/worldUi.ts';
import { ROOM_ICONS } from '../ui/items.ts';

/** Choix de la pièce affichée. Toucher la pièce où se trouve le personnage reprend son suivi. */
export function RoomTabs() {
  const characterRoom = useApp((s) => s.character?.activity.roomId);
  const name = useApp((s) => s.character?.name ?? '');
  const target = useWorldUi((s) => s.target);
  const viewed = useWorldUi((s) => s.viewed);
  const showRoom = useWorldUi((s) => s.showRoom);

  return (
    <nav aria-label="Pièces" className="flex items-center gap-1 rounded-full bg-white/80 p-1 shadow-soft backdrop-blur">
      {ROOM_LIST.map((room) => {
        const here = room.id === characterRoom;
        return (
          <button
            key={room.id}
            type="button"
            aria-pressed={viewed === room.id}
            onClick={() => showRoom(here ? 'follow' : room.id)}
            title={here ? `${room.name} (${name} est ici)` : room.name}
            className={`relative flex min-h-9 items-center gap-1 rounded-full px-3 text-sm font-bold transition-colors focus-visible:outline-2 focus-visible:outline-rose-400 ${
              viewed === room.id ? 'bg-rose-400 text-white' : 'text-ink hover:bg-rose-50'
            }`}
          >
            <span aria-hidden>{ROOM_ICONS[room.id]}</span>
            <span className="sr-only sm:not-sr-only">{room.name}</span>
            {here && (
              <>
                <span aria-hidden className="absolute -top-0.5 -right-0.5 size-2.5 rounded-full border-2 border-white bg-peach-300" />
                <span className="sr-only"> ({name} est ici)</span>
              </>
            )}
          </button>
        );
      })}
      {target !== 'follow' && (
        <button
          type="button"
          onClick={() => showRoom('follow')}
          className="min-h-9 rounded-full px-3 text-sm font-bold text-rose-500 hover:bg-rose-50 focus-visible:outline-2 focus-visible:outline-rose-400"
        >
          <span aria-hidden>📍</span> Suivre {name}
        </button>
      )}
    </nav>
  );
}
