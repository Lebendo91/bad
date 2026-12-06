import { FLOORS, ITEMS, ROOM_THEME_OPTIONS, ROOMS, WALLPAPERS } from '@kokoro/shared';
import { useState } from 'react';
import { api } from '../lib/api.ts';
import { useApp } from '../lib/store.ts';
import { useAction } from '../lib/useAction.ts';
import { findObject, freeSlotsFor, useWorldUi } from '../lib/worldUi.ts';
import { itemIcon } from '../ui/items.ts';
import { Button, ErrorText } from '../ui/kit.tsx';

/**
 * Mode décoration : poser un objet de l'inventaire, déplacer ou ranger un objet de la scène,
 * changer le papier peint et le sol de la pièce affichée. Remplace la barre d'actions.
 */
export function DecorTray() {
  const world = useApp((s) => s.world);
  const inventory = useApp((s) => s.inventory);
  const viewed = useWorldUi((s) => s.viewed);
  const selection = useWorldUi((s) => s.selection);
  const select = useWorldUi((s) => s.select);
  const setDecorMode = useWorldUi((s) => s.setDecorMode);
  const [tab, setTab] = useState<'objects' | 'walls'>('objects');
  const { busy, error, run } = useAction();

  const room = ROOMS[viewed];
  const roomView = world?.rooms.find((r) => r.id === viewed);
  const placeable = inventory.filter((entry) => (ITEMS[entry.itemId]?.rooms.length ?? 0) > 0);
  const selectedObject = selection?.kind === 'object' ? findObject(world, selection.objectId) : undefined;
  const selectedItemId = selection?.kind === 'item' ? selection.itemId : selectedObject?.itemId;
  const selectedItem = selectedItemId ? ITEMS[selectedItemId] : undefined;
  const freeSlots = world && selectedItemId ? freeSlotsFor(world, viewed, selectedItemId, selectedObject?.id) : [];
  const elsewhere = selectedItem?.rooms.filter((r) => r !== viewed).map((r) => ROOMS[r].name) ?? [];

  let hint = 'Choisis un objet de ton inventaire, ou touche un objet de la pièce pour le déplacer.';
  if (selectedItem && !selectedItem.rooms.includes(viewed)) hint = `${selectedItem.name} ne va pas ici. Pièces possibles : ${elsewhere.join(', ')}.`;
  else if (selectedItem && freeSlots.length === 0)
    hint = `Plus de place libre pour ${selectedItem.name} ici${elsewhere.length ? ` : essaie ${elsewhere.join(' ou ')}` : ''}.`;
  else if (selectedItem) hint = `Touche un emplacement en surbrillance pour ${selectedObject ? 'déplacer' : 'poser'} ${selectedItem.name}.`;

  return (
    // Sur grand écran, panneau latéral : le centre de la pièce reste visible pendant qu'on décore.
    <section
      aria-label="Décoration"
      className="pointer-events-auto w-full max-w-2xl rounded-[2rem] bg-cream-50/95 p-3 shadow-float backdrop-blur md:absolute md:right-3 md:bottom-3 md:w-[24rem]"
    >
      <header className="flex items-center justify-between gap-2 px-1">
        <h2 className="font-extrabold">
          <span aria-hidden>🎨</span> Décoration · {room.name}
        </h2>
        <Button onClick={() => setDecorMode(false)}>Terminer</Button>
      </header>

      <div role="tablist" aria-label="Que décorer ?" className="mt-2 flex gap-1 px-1">
        {(
          [
            ['objects', 'Objets'],
            ['walls', 'Murs et sol'],
          ] as const
        ).map(([id, label]) => (
          <button
            key={id}
            type="button"
            role="tab"
            aria-selected={tab === id}
            onClick={() => setTab(id)}
            className={`rounded-full px-3 py-1 text-sm font-bold ${tab === id ? 'bg-lavender-100 text-lavender-500' : 'text-ink-soft hover:bg-rose-50'}`}
          >
            {label}
          </button>
        ))}
      </div>

      {tab === 'objects' ? (
        <div role="tabpanel" className="mt-2">
          <p aria-live="polite" className="px-1 text-sm text-ink-soft">
            {hint}
          </p>
          {selectedObject && selectedItem && (
            <div className="mt-2 flex flex-wrap items-center gap-2 px-1">
              <span className="font-bold">
                <span aria-hidden>{itemIcon(selectedItem.id)}</span> {selectedItem.name}
              </span>
              {selectedObject.gifted ? (
                <Button
                  variant="soft"
                  disabled={busy}
                  onClick={() => void run(() => api.move(selectedObject.id, viewed, null)).then((ok) => ok && select(null))}
                >
                  Mettre de côté
                </Button>
              ) : (
                <Button variant="soft" disabled={busy} onClick={() => void run(() => api.pickUp(selectedObject.id)).then((ok) => ok && select(null))}>
                  Ranger dans l'inventaire
                </Button>
              )}
              <Button variant="ghost" onClick={() => select(null)}>
                Annuler
              </Button>
              {selectedObject.gifted && <span className="text-xs text-ink-soft">C'est un cadeau : il reste à ton compagnon, dans cette pièce.</span>}
            </div>
          )}
          {placeable.length === 0 ? (
            <p className="mt-2 px-1 text-sm">Ton inventaire est vide : la boutique propose de quoi décorer.</p>
          ) : (
            <ul className="mt-2 flex gap-2 overflow-x-auto px-1 pb-1">
              {placeable.map((entry) => {
                const item = ITEMS[entry.itemId];
                if (!item) return null;
                const fits = item.rooms.includes(viewed);
                const selected = selection?.kind === 'item' && selection.itemId === entry.itemId;
                return (
                  <li key={entry.id} className="shrink-0">
                    <button
                      type="button"
                      aria-pressed={selected}
                      onClick={() => select(selected ? null : { kind: 'item', itemId: entry.itemId })}
                      title={fits ? item.name : `${item.name} (va dans : ${item.rooms.map((r) => ROOMS[r].name).join(', ')})`}
                      className={`flex w-20 flex-col items-center gap-0.5 rounded-2xl border-2 p-2 text-center text-xs font-bold ${
                        selected ? 'border-rose-400 bg-rose-50' : 'border-transparent bg-white'
                      } ${fits ? '' : 'opacity-50'}`}
                    >
                      <span aria-hidden className="text-2xl">
                        {itemIcon(item.id)}
                      </span>
                      <span className="line-clamp-2 leading-tight">{item.name}</span>
                      {entry.quantity > 1 && <span className="text-ink-soft">×{entry.quantity}</span>}
                    </button>
                  </li>
                );
              })}
            </ul>
          )}
        </div>
      ) : (
        <WallsAndFloor busy={busy} run={run} />
      )}
      {error && (
        <div className="mt-2 px-1">
          <ErrorText>{error}</ErrorText>
        </div>
      )}
      {roomView && roomView.stored.length > 0 && tab === 'objects' && (
        <p className="mt-1 px-1 text-xs text-ink-soft">
          Mis de côté dans cette pièce : {roomView.stored.map((o) => ITEMS[o.itemId]?.name ?? 'objet').join(', ')}.
        </p>
      )}
    </section>
  );
}

function WallsAndFloor({ busy, run }: Pick<ReturnType<typeof useAction>, 'busy' | 'run'>) {
  const viewed = useWorldUi((s) => s.viewed);
  const roomView = useApp((s) => s.world?.rooms.find((r) => r.id === viewed));
  const options = ROOM_THEME_OPTIONS[viewed];
  if (options.wallpapers.length <= 1 && options.floors.length <= 1)
    return <p className="mt-2 px-1 text-sm text-ink-soft">Le jardin garde son ciel et son herbe.</p>;

  const swatch = (kind: 'wallpaper' | 'floor', id: string, label: string, base: string, accent: string) => {
    const current = (kind === 'wallpaper' ? roomView?.wallpaper : roomView?.floor) === id;
    return (
      <li key={id} className="shrink-0">
        <button
          type="button"
          aria-pressed={current}
          disabled={busy || current}
          onClick={() => void run(() => api.decorate(viewed, { [kind]: id }))}
          className={`flex w-20 flex-col items-center gap-1 rounded-2xl border-2 p-2 text-xs font-bold ${current ? 'border-rose-400 bg-rose-50' : 'border-transparent bg-white'}`}
        >
          <span
            aria-hidden
            className="block size-9 rounded-xl border border-ink/10"
            style={{ background: `linear-gradient(135deg, ${base} 55%, ${accent} 55%)` }}
          />
          <span className="leading-tight">{label}</span>
        </button>
      </li>
    );
  };

  return (
    <div role="tabpanel" className="mt-2 flex flex-col gap-2">
      <p className="px-1 text-sm font-bold text-ink-soft">Papier peint</p>
      <ul className="flex gap-2 overflow-x-auto px-1 pb-1">
        {options.wallpapers.map((id) => {
          const w = WALLPAPERS[id];
          return w ? swatch('wallpaper', id, w.name, w.base, w.accent) : null;
        })}
      </ul>
      <p className="px-1 text-sm font-bold text-ink-soft">Sol</p>
      <ul className="flex gap-2 overflow-x-auto px-1 pb-1">
        {options.floors.map((id) => {
          const f = FLOORS[id];
          return f ? swatch('floor', id, f.name, f.base, f.accent) : null;
        })}
      </ul>
    </div>
  );
}
