import { ROOMS } from '@kokoro/shared';
import { useEffect } from 'react';
import { useChat } from '../lib/chatStore.ts';
import { type Panel, useApp } from '../lib/store.ts';
import { useLifeLoop } from '../lib/useLifeLoop.ts';
import { useWorldUi } from '../lib/worldUi.ts';
import { EXPRESSION_EMOJI } from '../ui/expressions.ts';
import { Button, Chip, Gauge, Sheet } from '../ui/kit.tsx';
import { ActionBar } from './ActionBar.tsx';
import { ChatDock } from './ChatDock.tsx';
import { DecorTray } from './DecorTray.tsx';
import { InventoryPanel, ShopPanel } from './itemPanels.tsx';
import { NotificationsPanel } from './NotificationsPanel.tsx';
import { MemoriesPanel, ProfilePanel, SettingsPanel } from './panels.tsx';
import { RoomTabs } from './RoomTabs.tsx';
import { WelcomeBack } from './WelcomeBack.tsx';
import { WorldStage } from './WorldStage.tsx';

const NEEDS = [
  { key: 'hunger', label: 'Faim', icon: '🍙', color: 'var(--color-peach-300)' },
  { key: 'thirst', label: 'Soif', icon: '💧', color: 'var(--color-sky-300)' },
  { key: 'energy', label: 'Énergie', icon: '⚡', color: 'var(--color-lavender-300)' },
  { key: 'fun', label: 'Amusement', icon: '🎈', color: 'var(--color-rose-300)' },
  { key: 'social', label: 'Compagnie', icon: '💗', color: 'var(--color-rose-400)' },
] as const;

const PANEL_TITLES: Record<Exclude<Panel, null>, string> = {
  profile: 'Profil',
  memories: 'Souvenirs',
  settings: 'Réglages',
  inventory: 'Offrir un cadeau',
  shop: 'Boutique',
  notifications: 'Notifications',
};

const MENU: { id: Exclude<Panel, null>; label: string; icon: string }[] = [
  { id: 'notifications', label: 'Notifications', icon: '🔔' },
  { id: 'profile', label: 'Profil', icon: '🌸' },
  { id: 'memories', label: 'Souvenirs', icon: '📔' },
  { id: 'settings', label: 'Réglages', icon: '⚙️' },
];

export function MainScreen() {
  const character = useApp((s) => s.character);
  const panel = useApp((s) => s.panel);
  const openPanel = useApp((s) => s.openPanel);
  const loadInventory = useApp((s) => s.loadInventory);
  const stars = useApp((s) => s.stars);
  const ai = useApp((s) => s.ai);
  const chatOpen = useChat((s) => s.open);
  const unread = useApp((s) => s.unreadNotifications);
  const decorMode = useWorldUi((s) => s.decorMode);

  useLifeLoop();

  useEffect(() => {
    void loadInventory().catch(() => undefined);
  }, [loadInventory]);

  if (!character) return null;
  const room = ROOMS[character.activity.roomId];

  return (
    <main className="relative flex h-full flex-col overflow-hidden bg-gradient-to-b from-sky-100 to-cream-100 md:flex-row">
      <div className="relative flex min-h-0 min-w-0 flex-1 flex-col">
        {/* La scène occupe toute la colonne ; l'interface flotte au-dessus et laisse passer les touchers. */}
        <section className="absolute inset-0" aria-label="Monde du personnage">
          <WorldStage />
        </section>
        {!ai?.configured && (
          <p className="relative z-20 bg-lavender-100/90 px-4 py-1 text-center text-xs font-bold text-lavender-500">
            Mode sans IA : conversation libre indisponible sur ce serveur.
          </p>
        )}
        <header className="pointer-events-none relative z-10 flex items-start justify-between gap-3 p-4">
          <div className="pointer-events-auto flex flex-col items-start gap-1.5">
            <h1 className="text-2xl font-extrabold text-rose-500 [text-shadow:0_1px_0_white]">{character.name}</h1>
            <Chip>
              {EXPRESSION_EMOJI[character.mood.expression]} {character.mood.label}
            </Chip>
            <span className="hidden sm:block">
              <Chip>
                {character.activity.label} · {room.name}
              </Chip>
            </span>
            <Chip className="text-amber-500">
              <span aria-hidden>⭐</span> {stars}
              <span className="sr-only"> étoiles</span>
            </Chip>
          </div>
          <div className="pointer-events-auto flex flex-col items-end gap-2">
            <nav className="flex gap-1" aria-label="Menu">
              {MENU.map((m) => (
                <Button
                  key={m.id}
                  variant="soft"
                  className="relative size-10 px-0"
                  onClick={() => openPanel(m.id)}
                  aria-label={m.id === 'notifications' && unread > 0 ? `${m.label} (${unread} non lue${unread > 1 ? 's' : ''})` : m.label}
                  title={m.label}
                >
                  <span aria-hidden>{m.icon}</span>
                  {m.id === 'notifications' && unread > 0 && (
                    <span
                      aria-hidden
                      className="absolute -top-1 -right-1 grid min-w-5 place-items-center rounded-full bg-rose-400 px-1 text-xs font-extrabold text-white"
                    >
                      {unread > 9 ? '9+' : unread}
                    </span>
                  )}
                </Button>
              ))}
            </nav>
            <div className="w-44 rounded-3xl bg-white/75 p-3 shadow-soft backdrop-blur">
              {NEEDS.map((n) => (
                <Gauge key={n.key} label={n.label} icon={n.icon} color={n.color} value={character.needs[n.key]} />
              ))}
            </div>
          </div>
        </header>

        <div className="pointer-events-none relative min-h-0 flex-1">
          <WelcomeBack />
        </div>

        <div className="pointer-events-none relative z-10 flex flex-col items-center gap-2 px-3 pb-3">
          <div className="pointer-events-auto">
            <RoomTabs />
          </div>
          {decorMode ? <DecorTray /> : <ActionBar />}
        </div>

        <Sheet open={panel !== null} title={panel ? PANEL_TITLES[panel] : ''} onClose={() => openPanel(null)}>
          {panel === 'profile' && <ProfilePanel />}
          {panel === 'memories' && <MemoriesPanel />}
          {panel === 'settings' && <SettingsPanel />}
          {panel === 'inventory' && <InventoryPanel />}
          {panel === 'shop' && <ShopPanel />}
          {panel === 'notifications' && <NotificationsPanel />}
        </Sheet>
      </div>
      {chatOpen && <ChatDock />}
    </main>
  );
}
