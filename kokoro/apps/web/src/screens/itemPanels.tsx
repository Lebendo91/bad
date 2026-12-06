import { ITEMS, type ItemCategory, type ShopItemView } from '@kokoro/shared';
import { useCallback, useEffect, useState } from 'react';
import { ApiError, api } from '../lib/api.ts';
import { useApp } from '../lib/store.ts';
import { CATEGORY_NAMES, itemIcon } from '../ui/items.ts';
import { Button, ErrorText } from '../ui/kit.tsx';

const message = (e: unknown) => (e instanceof ApiError ? e.message : 'Une erreur est survenue.');

/** Inventaire : offrir un objet au personnage (la réaction s'affiche dans la scène). */
export function InventoryPanel() {
  const inventory = useApp((s) => s.inventory);
  const loadInventory = useApp((s) => s.loadInventory);
  const applyAction = useApp((s) => s.applyAction);
  const openPanel = useApp((s) => s.openPanel);
  const name = useApp((s) => s.character?.name ?? '');
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    loadInventory().catch((e: unknown) => setError(message(e)));
  }, [loadInventory]);

  const gift = async (itemId: string) => {
    setBusy(itemId);
    setError(null);
    try {
      applyAction(await api.gift(itemId));
      // On referme pour laisser voir la réaction du personnage.
      openPanel(null);
    } catch (e) {
      setError(message(e));
    } finally {
      setBusy(null);
    }
  };

  const owned = inventory.filter((entry) => entry.quantity > 0 && ITEMS[entry.itemId]);
  return (
    <div className="flex flex-col gap-3">
      <ErrorText>{error}</ErrorText>
      {owned.length === 0 && <p className="py-6 text-center text-ink-soft">Ton inventaire est vide. Passe à la boutique !</p>}
      <ul className="grid grid-cols-1 gap-2 sm:grid-cols-2">
        {owned.map((entry) => {
          const item = ITEMS[entry.itemId];
          if (!item) return null;
          return (
            <li key={entry.id} className="flex items-center gap-3 rounded-3xl bg-white/80 p-3 shadow-soft">
              <span aria-hidden className="grid size-12 shrink-0 place-items-center rounded-2xl text-2xl" style={{ background: `${item.palette[0]}` }}>
                {itemIcon(item.id)}
              </span>
              <div className="min-w-0 flex-1">
                <p className="font-extrabold leading-tight">
                  {item.name} <span className="text-sm font-bold text-ink-soft">×{entry.quantity}</span>
                </p>
                <p className="truncate text-xs text-ink-soft">{item.description}</p>
              </div>
              <Button className="px-3.5 py-2 text-sm" disabled={busy !== null} onClick={() => void gift(item.id)} aria-label={`Offrir ${item.name} à ${name}`}>
                {busy === item.id ? '…' : '🎁 Offrir'}
              </Button>
            </li>
          );
        })}
      </ul>
    </div>
  );
}

/** Boutique : les objets se débloquent avec la relation, et se paient en étoiles. */
export function ShopPanel() {
  const stars = useApp((s) => s.stars);
  const setInventory = useApp((s) => s.setInventory);
  const [items, setItems] = useState<ShopItemView[] | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const load = useCallback(() => {
    api
      .shop()
      .then((r) => setItems(r.items))
      .catch((e: unknown) => setError(message(e)));
  }, []);
  useEffect(load, [load]);

  const buy = async (itemId: string) => {
    setBusy(itemId);
    setError(null);
    setNotice(null);
    try {
      const result = await api.buy(itemId);
      setInventory(result.inventory, result.stars);
      setItems((list) => list?.map((i) => (i.itemId === itemId ? { ...i, owned: i.owned + 1 } : i)) ?? null);
      setNotice(`${ITEMS[itemId]?.name ?? 'Objet'} ajouté à ton inventaire.`);
    } catch (e) {
      setError(message(e));
    } finally {
      setBusy(null);
    }
  };

  const groups = new Map<ItemCategory, ShopItemView[]>();
  for (const entry of items ?? []) {
    const item = ITEMS[entry.itemId];
    if (!item) continue;
    groups.set(item.category, [...(groups.get(item.category) ?? []), entry]);
  }

  return (
    <div className="flex flex-col gap-4">
      <p className="font-bold">
        Tes étoiles : <span className="text-amber-500">⭐ {stars}</span>
      </p>
      <ErrorText>{error}</ErrorText>
      {notice && (
        <p role="status" className="rounded-2xl bg-sky-100 px-4 py-2 text-sm font-bold text-ink">
          {notice}
        </p>
      )}
      {!items && !error && <p className="text-ink-soft">Chargement…</p>}
      {[...groups.entries()].map(([category, entries]) => (
        <section key={category}>
          <h3 className="mb-2 font-extrabold">{CATEGORY_NAMES[category]}</h3>
          <ul className="grid grid-cols-1 gap-2 sm:grid-cols-2">
            {entries.map((entry) => {
              const item = ITEMS[entry.itemId];
              if (!item) return null;
              const affordable = stars >= entry.price;
              return (
                <li key={entry.itemId} className={`flex items-center gap-3 rounded-3xl bg-white/80 p-3 shadow-soft ${entry.unlocked ? '' : 'opacity-60'}`}>
                  <span aria-hidden className="grid size-12 shrink-0 place-items-center rounded-2xl text-2xl" style={{ background: item.palette[0] }}>
                    {entry.unlocked ? itemIcon(item.id) : '🔒'}
                  </span>
                  <div className="min-w-0 flex-1">
                    <p className="font-extrabold leading-tight">{item.name}</p>
                    <p className="text-xs text-ink-soft">{entry.unlocked ? item.description : `Se débloque au niveau d'amitié ${entry.unlockLevel}.`}</p>
                    {entry.owned > 0 && <p className="text-xs font-bold text-lavender-500">Tu en as {entry.owned}</p>}
                  </div>
                  <Button
                    variant={affordable && entry.unlocked ? 'primary' : 'soft'}
                    className="px-3.5 py-2 text-sm"
                    disabled={!entry.unlocked || !affordable || busy !== null}
                    onClick={() => void buy(entry.itemId)}
                    aria-label={`Acheter ${item.name} pour ${entry.price} étoiles`}
                  >
                    {busy === entry.itemId ? '…' : `⭐ ${entry.price}`}
                  </Button>
                </li>
              );
            })}
          </ul>
        </section>
      ))}
    </div>
  );
}
