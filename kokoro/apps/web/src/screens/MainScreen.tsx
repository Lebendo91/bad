import { type Expression, ROOMS } from '@kokoro/shared';
import { useEffect } from 'react';
import { type Panel, useApp } from '../lib/store.ts';
import { Button, Chip, Gauge, Sheet } from '../ui/kit.tsx';
import { MemoriesPanel, ProfilePanel, SettingsPanel } from './panels.tsx';

const EXPRESSION_EMOJI: Record<Expression, string> = {
  neutral: '🙂',
  happy: '😊',
  joyful: '😄',
  sad: '😢',
  angry: '😠',
  surprised: '😮',
  thinking: '🤔',
  sleepy: '😪',
  asleep: '😴',
  shy: '☺️',
  curious: '👀',
  content: '😌',
  bored: '😑',
};

const NEEDS = [
  { key: 'hunger', label: 'Faim', icon: '🍙', color: 'var(--color-peach-300)' },
  { key: 'thirst', label: 'Soif', icon: '💧', color: 'var(--color-sky-300)' },
  { key: 'energy', label: 'Énergie', icon: '⚡', color: 'var(--color-lavender-300)' },
  { key: 'fun', label: 'Amusement', icon: '🎈', color: 'var(--color-rose-300)' },
  { key: 'social', label: 'Compagnie', icon: '💗', color: 'var(--color-rose-400)' },
] as const;

const PANELS: { id: Exclude<Panel, null>; label: string; icon: string; title: string }[] = [
  { id: 'profile', label: 'Profil', icon: '🌸', title: 'Profil' },
  { id: 'memories', label: 'Souvenirs', icon: '📔', title: 'Souvenirs' },
  { id: 'settings', label: 'Réglages', icon: '⚙️', title: 'Réglages' },
];

export function MainScreen() {
  const character = useApp((s) => s.character);
  const panel = useApp((s) => s.panel);
  const openPanel = useApp((s) => s.openPanel);
  const refresh = useApp((s) => s.refreshCharacter);
  const ai = useApp((s) => s.ai);

  // Rafraîchissement périodique en attendant le canal temps réel.
  useEffect(() => {
    const id = window.setInterval(() => void refresh().catch(() => undefined), 20_000);
    return () => window.clearInterval(id);
  }, [refresh]);

  if (!character) return null;
  const room = ROOMS[character.activity.roomId];
  const current = PANELS.find((p) => p.id === panel);

  return (
    <main className="relative flex h-full flex-col overflow-hidden bg-gradient-to-b from-sky-100 to-cream-100">
      {!ai?.configured && (
        <p className="z-20 bg-lavender-100 px-4 py-1 text-center text-xs font-bold text-lavender-500">Mode sans IA : conversation libre indisponible sur ce serveur.</p>
      )}
      <header className="z-10 flex items-start justify-between gap-3 p-4">
        <div>
          <h1 className="text-2xl font-extrabold text-rose-500">{character.name}</h1>
          <Chip>
            {EXPRESSION_EMOJI[character.mood.expression]} {character.mood.label}
          </Chip>
        </div>
        <div className="w-44 rounded-3xl bg-white/70 p-3 shadow-soft">
          {NEEDS.map((n) => (
            <Gauge key={n.key} label={n.label} icon={n.icon} color={n.color} value={character.needs[n.key]} />
          ))}
        </div>
      </header>

      <section className="relative flex-1" aria-label="Monde du personnage">
        <p className="absolute inset-x-0 top-1/2 text-center text-lg font-bold text-ink-soft">
          {character.name} {character.activity.label} · {room.name}
        </p>
      </section>

      <nav className="z-10 flex justify-center gap-2 p-4" aria-label="Navigation">
        {PANELS.map((p) => (
          <Button key={p.id} variant="soft" onClick={() => openPanel(p.id)}>
            <span aria-hidden>{p.icon}</span> {p.label}
          </Button>
        ))}
      </nav>

      <Sheet open={Boolean(current)} title={current?.title ?? ''} onClose={() => openPanel(null)}>
        {panel === 'profile' && <ProfilePanel />}
        {panel === 'memories' && <MemoriesPanel />}
        {panel === 'settings' && <SettingsPanel />}
      </Sheet>
    </main>
  );
}
