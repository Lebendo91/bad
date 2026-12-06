import type { InterestTag, MemoryType, MemoryView, ProfileView, TraitKey, UserSettings } from '@kokoro/shared';
import { useCallback, useEffect, useState } from 'react';
import { ApiError, api } from '../lib/api.ts';
import { useApp } from '../lib/store.ts';
import { Button, Chip, ErrorText, Gauge } from '../ui/kit.tsx';

const TRAIT_NAMES: Record<TraitKey, string> = {
  shyness: 'Timidité',
  curiosity: 'Curiosité',
  kindness: 'Gentillesse',
  humor: 'Humour',
  energy: 'Énergie',
  sociability: 'Sociabilité',
  creativity: 'Créativité',
  sensitivity: 'Sensibilité',
};
export const INTEREST_NAMES: Record<InterestTag, string> = {
  reading: 'Lecture',
  drawing: 'Dessin',
  nature: 'Nature',
  music: 'Musique',
  cooking: 'Cuisine',
  games: 'Jeux',
  stars: 'Étoiles',
};
const NEEDS = [
  { key: 'hunger', label: 'Faim', icon: '🍙', color: 'var(--color-peach-300)' },
  { key: 'thirst', label: 'Soif', icon: '💧', color: 'var(--color-sky-300)' },
  { key: 'energy', label: 'Énergie', icon: '⚡', color: 'var(--color-lavender-300)' },
  { key: 'fun', label: 'Amusement', icon: '🎈', color: 'var(--color-rose-300)' },
  { key: 'social', label: 'Compagnie', icon: '💗', color: 'var(--color-rose-400)' },
] as const;

const PHASE_NAMES = { morning: 'le matin', afternoon: "l'après-midi", evening: 'le soir', night: 'la nuit' } as const;

/** Chargement simple avec gestion d'erreur, pour les panneaux. */
function useLoad<T>(load: () => Promise<T>) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const reload = useCallback(() => {
    load()
      .then(setData)
      .catch((e: unknown) => setError(e instanceof ApiError ? e.message : 'Chargement impossible.'));
  }, [load]);
  useEffect(reload, [reload]);
  return { data, error, reload };
}

export function ProfilePanel() {
  const character = useApp((s) => s.character);
  const stars = useApp((s) => s.stars);
  const { data, error } = useLoad(useCallback(() => api.profile().then((r) => r.profile), []));
  if (!character) return null;
  const profile: ProfileView | null = data;
  return (
    <div className="flex flex-col gap-5">
      <ErrorText>{error}</ErrorText>
      {/* Les besoins ne sont plus affichés en permanence : on vient les voir ici. */}
      <section aria-label="En ce moment" className="rounded-3xl bg-cream-100/70 p-4">
        <p className="mb-2 font-bold">
          {character.activity.label} · {character.mood.label}
        </p>
        <div className="grid gap-x-6 sm:grid-cols-2">
          {NEEDS.map((n) => (
            <Gauge key={n.key} label={n.label} icon={n.icon} color={n.color} value={character.needs[n.key]} />
          ))}
        </div>
        <p className="mt-2 text-sm font-bold text-amber-500">
          <span aria-hidden>⭐</span> {stars} étoile{stars > 1 ? 's' : ''}
        </p>
      </section>
      <section>
        <p className="leading-relaxed">{character.identity.bio}</p>
        <p className="mt-2 text-sm text-ink-soft">
          {character.identity.ageLabel} · couleur préférée : {character.identity.favoriteColor} · rêve : {character.identity.dream}
        </p>
      </section>
      <section>
        <h3 className="mb-2 font-extrabold">Personnalité</h3>
        <div className="grid grid-cols-2 gap-x-4 gap-y-2">
          {(Object.keys(TRAIT_NAMES) as TraitKey[]).map((k) => (
            <div key={k}>
              <div className="flex flex-col text-sm">
                <span className="font-bold">{TRAIT_NAMES[k]}</span>
                <span className="text-xs text-ink-soft">{profile?.traitLabels[k] ?? '…'}</span>
              </div>
              <div className="h-2 overflow-hidden rounded-full bg-lavender-100">
                <div className="h-full rounded-full bg-lavender-300" style={{ width: `${Math.round(character.traits[k] * 100)}%` }} />
              </div>
            </div>
          ))}
        </div>
        <p className="mt-2 text-xs text-ink-soft">La personnalité évolue doucement avec le vécu, sans jamais perdre son caractère de naissance.</p>
      </section>
      <section>
        <h3 className="mb-2 font-extrabold">Centres d'intérêt</h3>
        <div className="flex flex-wrap gap-2">
          {(Object.entries(character.interests) as [InterestTag, number][])
            .sort((a, b) => b[1] - a[1])
            .map(([tag, value]) => (
              <Chip key={tag} className={profile?.passions.includes(tag) ? 'bg-rose-100' : ''}>
                {profile?.passions.includes(tag) ? '🔥' : ''} {INTEREST_NAMES[tag]} {Math.round(value * 100)}%
              </Chip>
            ))}
        </div>
      </section>
      {profile && profile.habits.length > 0 && (
        <section>
          <h3 className="mb-2 font-extrabold">Habitudes</h3>
          <ul className="list-inside list-disc text-sm">
            {profile.habits.map((h) => (
              <li key={`${h.kind}-${h.phase}`}>
                {PHASE_NAMES[h.phase]}, {character.name} {h.label}
              </li>
            ))}
          </ul>
        </section>
      )}
      {profile && (
        <section className="grid grid-cols-3 gap-2 text-center text-sm">
          <Stat label="jours ensemble" value={profile.stats.daysTogether} />
          <Stat label="souvenirs" value={profile.stats.memories} />
          <Stat label="activités" value={profile.stats.activitiesDone} />
          <Stat label="messages" value={profile.stats.totalMessages} />
          <Stat label="cadeaux reçus" value={profile.stats.giftsReceived} />
          <Stat label={character.relationship.title} value={`niv. ${character.relationship.level}`} />
        </section>
      )}
    </div>
  );
}

function Stat({ label, value }: { label: string; value: number | string }) {
  return (
    <div className="rounded-2xl bg-white/80 p-2">
      <div className="text-lg font-extrabold text-rose-500">{value}</div>
      <div className="text-xs text-ink-soft">{label}</div>
    </div>
  );
}

const MEMORY_TABS: { value: MemoryType | undefined; label: string }[] = [
  { value: undefined, label: 'Tout' },
  { value: 'episodic', label: 'Moments' },
  { value: 'semantic', label: 'Ce que je sais' },
  { value: 'personal', label: 'Moi' },
];

export function MemoriesPanel() {
  const [type, setType] = useState<MemoryType | undefined>(undefined);
  const { data, error, reload } = useLoad(useCallback(() => api.memories(type).then((r) => r.memories), [type]));
  const [actionError, setActionError] = useState<string | null>(null);

  async function act(fn: () => Promise<unknown>) {
    setActionError(null);
    try {
      await fn();
      reload();
    } catch (e) {
      setActionError(e instanceof ApiError ? e.message : 'Action impossible.');
    }
  }

  return (
    <div className="flex flex-col gap-3">
      <div className="flex gap-2 overflow-x-auto pb-1">
        {MEMORY_TABS.map((tab) => (
          <Button key={tab.label} variant={tab.value === type ? 'primary' : 'soft'} className="px-3 py-1.5 text-sm" onClick={() => setType(tab.value)}>
            {tab.label}
          </Button>
        ))}
      </div>
      <ErrorText>{error ?? actionError}</ErrorText>
      {data?.length === 0 && <p className="text-ink-soft">Pas encore de souvenirs ici.</p>}
      <ul className="flex flex-col gap-2">
        {data?.map((m: MemoryView) => (
          <li key={m.id} className="rounded-2xl bg-white/85 p-3 shadow-soft">
            <p>{m.content}</p>
            <div className="mt-1 flex items-center justify-between text-xs text-ink-soft">
              <time dateTime={m.occurredAt}>{new Date(m.occurredAt).toLocaleString('fr-FR', { dateStyle: 'medium', timeStyle: 'short' })}</time>
              <span className="flex gap-1">
                <Button variant="ghost" className="px-2 py-1 text-xs" aria-pressed={m.pinned} onClick={() => act(() => api.pinMemory(m.id, !m.pinned))}>
                  {m.pinned ? '📌 Épinglé' : 'Épingler'}
                </Button>
                <Button variant="ghost" className="px-2 py-1 text-xs" onClick={() => act(() => api.forgetMemory(m.id))}>
                  Oublier
                </Button>
              </span>
            </div>
          </li>
        ))}
      </ul>
    </div>
  );
}

export function SettingsPanel() {
  const user = useApp((s) => s.user);
  const setUser = useApp((s) => s.setUser);
  const logout = useApp((s) => s.logout);
  const ai = useApp((s) => s.ai);
  const [error, setError] = useState<string | null>(null);
  if (!user) return null;

  async function update(patch: Partial<UserSettings>) {
    setError(null);
    try {
      setUser((await api.updateSettings(patch)).user);
    } catch (e) {
      setError(e instanceof ApiError ? e.message : 'Réglage impossible.');
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <ErrorText>{error}</ErrorText>
      <label className="flex flex-col gap-1 font-bold">
        Fréquence des petits messages spontanés
        <select
          className="rounded-2xl bg-white px-4 py-2 font-medium"
          value={user.settings.notificationFrequency}
          onChange={(e) => update({ notificationFrequency: e.target.value as UserSettings['notificationFrequency'] })}
        >
          <option value="off">Jamais</option>
          <option value="rare">Rarement</option>
          <option value="normal">Normalement</option>
        </select>
      </label>
      <Toggle label="Réduire les animations" checked={user.settings.reducedMotion} onChange={(v) => update({ reducedMotion: v })} />
      <Toggle label="Sons" checked={user.settings.sound} onChange={(v) => update({ sound: v })} />
      <p className="text-sm text-ink-soft">Fuseau horaire : {user.settings.timezone}</p>
      <p className="rounded-2xl bg-lavender-100 p-3 text-sm">
        {ai?.configured
          ? ai.degraded
            ? 'IA configurée mais momentanément indisponible : les réponses de secours sont signalées comme telles.'
            : 'IA connectée (Groq).'
          : "Mode sans IA : aucune clé Groq n'est configurée sur le serveur. Le personnage vit et réagit, mais ne peut pas converser librement."}
      </p>
      <Button variant="danger" onClick={() => void logout()}>
        Me déconnecter
      </Button>
    </div>
  );
}

function Toggle({ label, checked, onChange }: { label: string; checked: boolean; onChange: (value: boolean) => void }) {
  return (
    <label className="flex cursor-pointer items-center justify-between font-bold">
      {label}
      <input type="checkbox" className="h-6 w-11 cursor-pointer accent-rose-400" checked={checked} onChange={(e) => onChange(e.target.checked)} />
    </label>
  );
}
