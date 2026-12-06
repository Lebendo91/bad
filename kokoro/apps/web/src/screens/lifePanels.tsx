import {
  ACCENT_COLORS,
  ACCESSORIES,
  ACCESSORY_LABELS,
  type Appearance,
  type ArtworkView,
  EYE_COLORS,
  HAIR_COLORS,
  HAIR_LABELS,
  HAIR_STYLES,
  type JournalEntryView,
  OUTFIT_COLORS,
  OUTFIT_LABELS,
  OUTFIT_STYLES,
  SKIN_TONES,
} from '@kokoro/shared';
import { useCallback, useEffect, useState } from 'react';
import { ApiError, api } from '../lib/api.ts';
import { useApp } from '../lib/store.ts';
import { ArtworkImage, FramedArtwork } from '../ui/ArtworkImage.tsx';
import { Button, ErrorText } from '../ui/kit.tsx';

export const JOURNAL_ICONS: Record<JournalEntryView['kind'], string> = {
  activity: '🍃',
  artwork: '🎨',
  passion: '💫',
  discovery: '✨',
  gift: '🎁',
  visit: '🥚',
  depleted: '🍽️',
};

const errorMessage = (e: unknown) => (e instanceof ApiError ? e.message : 'Chargement impossible.');

function useFormatters() {
  const timeZone = useApp((s) => s.user?.settings.timezone);
  return {
    time: new Intl.DateTimeFormat('fr-FR', { hour: '2-digit', minute: '2-digit', timeZone }),
    day: new Intl.DateTimeFormat('fr-FR', { weekday: 'long', day: 'numeric', month: 'long', timeZone }),
  };
}

/** Pages successives (curseur temporel) : la première vient du serveur au montage. */
function usePages<T>(load: (before?: string) => Promise<T[]>, dateOf: (item: T) => string) {
  const [items, setItems] = useState<T[] | null>(null);
  const [done, setDone] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const fetchPage = useCallback(
    async (before?: string) => {
      setBusy(true);
      try {
        const page = await load(before);
        setItems((current) => (before ? [...(current ?? []), ...page] : page));
        if (page.length === 0) setDone(true);
      } catch (e) {
        setError(errorMessage(e));
      } finally {
        setBusy(false);
      }
    },
    [load],
  );
  useEffect(() => {
    void fetchPage();
  }, [fetchPage]);
  const last = items?.at(-1);
  return { items, error, busy, done, more: () => last && void fetchPage(dateOf(last)) };
}

/** Journal de vie : ce qui s'est réellement passé, jour par jour (rien n'est inventé). */
export function JournalPanel() {
  const fmt = useFormatters();
  const loadEntries = useCallback((before?: string) => api.journal(before).then((r) => r.entries), []);
  const { items: entries, error, busy, done, more } = usePages(loadEntries, (e) => e.at);
  const [artworks, setArtworks] = useState<Map<string, ArtworkView>>(new Map());

  useEffect(() => {
    void api
      .artworks()
      .then((r) => setArtworks(new Map(r.artworks.map((a) => [a.id, a]))))
      .catch(() => undefined);
  }, []);

  if (!entries) return error ? <ErrorText>{error}</ErrorText> : <p className="text-ink-soft">Chargement…</p>;
  if (entries.length === 0) return <p className="text-ink-soft">Le journal est encore vide : la vie ne fait que commencer.</p>;

  const days: { label: string; entries: JournalEntryView[] }[] = [];
  for (const entry of entries) {
    const label = fmt.day.format(new Date(entry.at));
    const group = days.at(-1);
    if (group?.label === label) group.entries.push(entry);
    else days.push({ label, entries: [entry] });
  }

  return (
    <div className="flex flex-col gap-5">
      <ErrorText>{error}</ErrorText>
      {days.map((day) => (
        <section key={day.label}>
          <h3 className="mb-2 font-extrabold capitalize text-lavender-500">{day.label}</h3>
          <ol className="flex flex-col gap-2">
            {day.entries.map((entry) => {
              const artwork = entry.artworkId ? artworks.get(entry.artworkId) : undefined;
              return (
                <li key={entry.id} className="flex items-start gap-3 rounded-2xl bg-cream-100/70 px-3 py-2">
                  <span aria-hidden className="pt-0.5 text-lg">
                    {JOURNAL_ICONS[entry.kind]}
                  </span>
                  <div className="min-w-0 flex-1">
                    <p className="leading-snug">{entry.text}</p>
                    <time dateTime={entry.at} className="text-xs font-bold text-ink-soft">
                      {fmt.time.format(new Date(entry.at))}
                    </time>
                  </div>
                  {artwork && <ArtworkImage artwork={artwork} className="w-20 shrink-0 shadow-soft" />}
                </li>
              );
            })}
          </ol>
        </section>
      ))}
      {!done && (
        <Button variant="soft" disabled={busy} onClick={more}>
          Plus ancien…
        </Button>
      )}
    </div>
  );
}

/** Galerie : toutes les créations, chacune redessinée à partir de son sujet et de sa graine. */
export function GalleryPanel() {
  const fmt = useFormatters();
  const name = useApp((s) => s.character?.name ?? '');
  const loadArtworks = useCallback((before?: string) => api.artworks(before).then((r) => r.artworks), []);
  const { items, error, busy, done, more } = usePages(loadArtworks, (a) => a.createdAt);
  if (!items) return error ? <ErrorText>{error}</ErrorText> : <p className="text-ink-soft">Chargement…</p>;
  if (items.length === 0) return <p className="text-ink-soft">{name} n'a pas encore terminé de dessin. Propose-lui d'aller au chevalet !</p>;
  return (
    <div className="flex flex-col gap-4">
      <ErrorText>{error}</ErrorText>
      <ul className="grid grid-cols-2 gap-4 sm:grid-cols-3">
        {items.map((artwork) => (
          <li key={artwork.id}>
            <FramedArtwork artwork={artwork} />
            <p className="mt-0.5 text-center text-xs font-bold text-ink-soft">{fmt.day.format(new Date(artwork.createdAt))}</p>
          </li>
        ))}
      </ul>
      {!done && items.length >= 24 && (
        <Button variant="soft" disabled={busy} onClick={more}>
          Plus anciennes…
        </Button>
      )}
    </div>
  );
}

type ColorKey = 'hairColor' | 'eyeColor' | 'skinTone' | 'outfitColor' | 'accentColor';
const COLOR_ROWS: { key: ColorKey; label: string; values: readonly string[] }[] = [
  { key: 'hairColor', label: 'Cheveux', values: HAIR_COLORS },
  { key: 'eyeColor', label: 'Yeux', values: EYE_COLORS },
  { key: 'skinTone', label: 'Peau', values: SKIN_TONES },
  { key: 'outfitColor', label: 'Tenue', values: OUTFIT_COLORS },
  { key: 'accentColor', label: 'Détails', values: ACCENT_COLORS },
];

/** Personnalisation : chaque choix est enregistré tout de suite et se voit dans la scène. */
export function AppearancePanel() {
  const character = useApp((s) => s.character);
  const setCharacter = useApp((s) => s.setCharacter);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  if (!character) return null;
  const look = character.appearance;

  const change = async (patch: Partial<Appearance>) => {
    setBusy(true);
    setError(null);
    try {
      setCharacter((await api.updateAppearance(patch)).character);
    } catch (e) {
      setError(errorMessage(e));
    } finally {
      setBusy(false);
    }
  };

  const choice = <K extends 'hairStyle' | 'outfitStyle' | 'accessory'>(
    key: K,
    values: readonly Appearance[K][],
    labels: Record<string, string>,
    label: string,
  ) => (
    <fieldset className="flex flex-col gap-2">
      <legend className="mb-1 font-extrabold">{label}</legend>
      <div className="flex flex-wrap gap-1.5">
        {values.map((value) => {
          const selected = (look[key] ?? (key === 'outfitStyle' ? 'dress' : undefined)) === value;
          return (
            <button
              key={String(value)}
              type="button"
              disabled={busy}
              aria-pressed={selected}
              onClick={() => void change({ [key]: value } as Partial<Appearance>)}
              className={`rounded-full px-3 py-1.5 text-sm font-bold transition focus-visible:outline-2 focus-visible:outline-rose-400 disabled:opacity-60 ${
                selected ? 'bg-lavender-500 text-white' : 'bg-white text-ink shadow-soft hover:bg-lavender-100'
              }`}
            >
              {labels[String(value)]}
            </button>
          );
        })}
      </div>
    </fieldset>
  );

  return (
    <div className="flex flex-col gap-5">
      <p className="text-sm text-ink-soft">Chaque choix s'applique tout de suite, et {character.name} le garde.</p>
      <ErrorText>{error}</ErrorText>
      {choice('outfitStyle', OUTFIT_STYLES, OUTFIT_LABELS, 'Tenue')}
      {choice('accessory', ACCESSORIES, ACCESSORY_LABELS, 'Accessoire')}
      {choice('hairStyle', HAIR_STYLES, HAIR_LABELS, 'Coiffure')}
      {COLOR_ROWS.map((row) => (
        <fieldset key={row.key} className="flex flex-col gap-2">
          <legend className="mb-1 font-extrabold">{row.label}</legend>
          <div className="flex flex-wrap gap-2">
            {row.values.map((color) => {
              const selected = look[row.key].toLowerCase() === color.toLowerCase();
              return (
                <button
                  key={color}
                  type="button"
                  disabled={busy}
                  aria-pressed={selected}
                  aria-label={`${row.label} ${color}`}
                  title={color}
                  onClick={() => void change({ [row.key]: color })}
                  style={{ backgroundColor: color }}
                  className={`size-9 rounded-full border-2 shadow-soft transition focus-visible:outline-2 focus-visible:outline-rose-400 disabled:opacity-60 ${
                    selected ? 'scale-110 border-ink ring-2 ring-white' : 'border-white'
                  }`}
                />
              );
            })}
          </div>
        </fieldset>
      ))}
    </div>
  );
}
