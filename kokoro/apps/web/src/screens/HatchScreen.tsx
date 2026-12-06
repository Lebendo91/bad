import type { CharacterView } from '@kokoro/shared';
import { motion, useReducedMotion } from 'motion/react';
import { type FormEvent, useState } from 'react';
import { ApiError, api } from '../lib/api.ts';
import { useApp } from '../lib/store.ts';
import { Button, Card, Chip, ErrorText, Field } from '../ui/kit.tsx';

const TAPS_TO_CRACK = 3;
const PRONOUNS = [
  { value: 'elle', label: 'Elle' },
  { value: 'il', label: 'Il' },
  { value: 'iel', label: 'Iel' },
] as const;

export function HatchScreen() {
  const character = useApp((s) => s.character);
  const setCharacter = useApp((s) => s.setCharacter);
  const reduceMotion = useReducedMotion();
  const [taps, setTaps] = useState(0);
  const [pronoun, setPronoun] = useState<'il' | 'elle' | 'iel'>(character?.identity.pronoun ?? 'elle');
  const [born, setBorn] = useState<CharacterView | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  if (!character) return null;

  async function onSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const name = String(new FormData(event.currentTarget).get('name') ?? '');
    setBusy(true);
    setError(null);
    try {
      const { character: hatched } = await api.hatch({ name, pronoun });
      setBorn(hatched);
    } catch (e) {
      setError(e instanceof ApiError ? e.message : 'Une erreur est survenue.');
    } finally {
      setBusy(false);
    }
  }

  if (born) {
    return (
      <main className="grid min-h-full place-items-center bg-gradient-to-b from-sky-100 via-cream-100 to-rose-100 p-6">
        <motion.div initial={{ opacity: 0, scale: 0.9 }} animate={{ opacity: 1, scale: 1 }} className="w-full max-w-md">
          <Card className="text-center">
            <p className="text-sm font-bold text-ink-soft">Bienvenue au monde</p>
            <h1 className="mb-2 text-4xl font-extrabold text-rose-500">{born.name}</h1>
            <p className="mb-4 italic text-ink-soft">« {born.identity.catchphrase} »</p>
            <p className="mb-4 text-left leading-relaxed">{born.identity.bio}</p>
            <div className="mb-4 flex flex-wrap justify-center gap-2">
              <Chip>🎂 {born.identity.ageLabel}</Chip>
              <Chip>🎨 {born.identity.favoriteColor}</Chip>
              {born.identity.likes.map((like) => (
                <Chip key={like} className="bg-rose-50">
                  💗 {like}
                </Chip>
              ))}
            </div>
            <p className="mb-5 text-sm text-ink-soft">Son rêve : {born.identity.dream}</p>
            <Button onClick={() => setCharacter(born)}>Entrer dans son monde</Button>
          </Card>
        </motion.div>
      </main>
    );
  }

  const cracked = taps >= TAPS_TO_CRACK;
  return (
    <main className="grid min-h-full place-items-center bg-gradient-to-b from-lavender-100 via-cream-100 to-peach-100 p-6">
      <div className="flex w-full max-w-sm flex-col items-center gap-6">
        <motion.button
          type="button"
          aria-label={cracked ? "L'œuf se fissure" : "Toquer doucement à l'œuf"}
          onClick={() => setTaps((n) => Math.min(TAPS_TO_CRACK, n + 1))}
          animate={reduceMotion ? {} : { rotate: taps > 0 ? [0, -8, 8, -4, 0] : [0, -2, 2, 0], y: [0, -4, 0] }}
          transition={{ duration: taps > 0 ? 0.5 : 2.4, repeat: taps > 0 ? 0 : Number.POSITIVE_INFINITY, ease: 'easeInOut' }}
          key={taps}
          className="rounded-full outline-none"
        >
          <Egg cracks={taps} color={character.appearance.accentColor} spot={character.appearance.outfitColor} />
        </motion.button>
        {!cracked ? (
          <p className="text-center font-bold text-ink-soft">Quelque chose bouge à l'intérieur… Toque doucement à l'œuf.</p>
        ) : (
          <Card className="w-full">
            <form className="flex flex-col gap-4" onSubmit={onSubmit}>
              <p className="text-center font-bold">L'œuf s'ouvre ! Comment veux-tu l'appeler ?</p>
              <Field label="Son prénom" name="name" required maxLength={20} autoFocus autoComplete="off" />
              <fieldset className="flex flex-col gap-2">
                <legend className="mb-1 text-sm font-bold text-ink-soft">Pour parler de ce petit être, on dira…</legend>
                <div className="flex gap-2">
                  {PRONOUNS.map((p) => (
                    <label
                      key={p.value}
                      className={`flex-1 cursor-pointer rounded-full px-3 py-2 text-center font-bold transition ${pronoun === p.value ? 'bg-lavender-300 text-white' : 'bg-lavender-100'}`}
                    >
                      <input
                        type="radio"
                        name="pronoun"
                        value={p.value}
                        checked={pronoun === p.value}
                        onChange={() => setPronoun(p.value)}
                        className="sr-only"
                      />
                      {p.label}
                    </label>
                  ))}
                </div>
              </fieldset>
              <ErrorText>{error}</ErrorText>
              <Button type="submit" disabled={busy}>
                {busy ? '…' : 'Faire éclore'}
              </Button>
            </form>
          </Card>
        )}
      </div>
    </main>
  );
}

function Egg({ cracks, color, spot }: { cracks: number; color: string; spot: string }) {
  return (
    <svg width="180" height="220" viewBox="0 0 180 220" role="img" aria-hidden>
      <ellipse cx="90" cy="206" rx="52" ry="8" fill="#5b4b6b" opacity="0.12" />
      <path
        d="M90 8 C 140 8, 168 100, 164 140 C 160 186, 128 204, 90 204 C 52 204, 20 186, 16 140 C 12 100, 40 8, 90 8 Z"
        fill="#fffbf6"
        stroke="#f4b6c2"
        strokeWidth="4"
      />
      <circle cx="62" cy="78" r="12" fill={spot} opacity="0.55" />
      <circle cx="118" cy="120" r="16" fill={color} opacity="0.45" />
      <circle cx="70" cy="150" r="9" fill={color} opacity="0.4" />
      <circle cx="122" cy="62" r="7" fill={spot} opacity="0.5" />
      {cracks >= 1 && <path d="M70 60 l10 12 l-8 10 l12 10" fill="none" stroke="#8a7a99" strokeWidth="3" strokeLinecap="round" />}
      {cracks >= 2 && <path d="M120 96 l-12 10 l10 8 l-10 12" fill="none" stroke="#8a7a99" strokeWidth="3" strokeLinecap="round" />}
      {cracks >= 3 && <path d="M30 120 l20 -6 l12 10 l18 -8 l16 10 l20 -8 l16 8 l20 -6" fill="none" stroke="#8a7a99" strokeWidth="3" strokeLinecap="round" />}
    </svg>
  );
}
