import { AnimatePresence, motion } from 'motion/react';
import { useEffect, useRef, useState } from 'react';
import { useChat } from '../lib/chatStore.ts';
import { type Panel, useApp } from '../lib/store.ts';
import { useLifeLoop } from '../lib/useLifeLoop.ts';
import { useWorldUi } from '../lib/worldUi.ts';
import { EXPRESSION_EMOJI } from '../ui/expressions.ts';
import { Button, Sheet } from '../ui/kit.tsx';
import { ActionBar } from './ActionBar.tsx';
import { ChatDock } from './ChatDock.tsx';
import { DecorTray } from './DecorTray.tsx';
import { InventoryPanel, ShopPanel } from './itemPanels.tsx';
import { AppearancePanel, GalleryPanel, JournalPanel } from './lifePanels.tsx';
import { NarrationStrip } from './NarrationStrip.tsx';
import { NotificationsPanel } from './NotificationsPanel.tsx';
import { MemoriesPanel, ProfilePanel, SettingsPanel } from './panels.tsx';
import { RoomTabs } from './RoomTabs.tsx';
import { WelcomeBack } from './WelcomeBack.tsx';
import { WorldStage } from './WorldStage.tsx';

const PANEL_TITLES: Record<Exclude<Panel, null>, string> = {
  profile: 'Profil',
  appearance: 'Apparence',
  journal: 'Journal de vie',
  gallery: 'Galerie des créations',
  memories: 'Souvenirs',
  settings: 'Réglages',
  inventory: 'Offrir un cadeau',
  shop: 'Boutique',
  notifications: 'Notifications',
};

const MENU: { id: Exclude<Panel, null>; label: string; icon: string }[] = [
  { id: 'journal', label: 'Journal de vie', icon: '📖' },
  { id: 'gallery', label: 'Galerie des créations', icon: '🖼️' },
  { id: 'profile', label: 'Profil', icon: '🌸' },
  { id: 'appearance', label: 'Apparence', icon: '🪞' },
  { id: 'memories', label: 'Souvenirs', icon: '📔' },
  { id: 'settings', label: 'Réglages', icon: '⚙️' },
];

/** Menu replié : l'écran principal garde le monde au centre, sans jauges permanentes. */
function MainMenu() {
  const openPanel = useApp((s) => s.openPanel);
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!open) return;
    const close = (event: PointerEvent | KeyboardEvent) => {
      if (event instanceof KeyboardEvent ? event.key === 'Escape' : !ref.current?.contains(event.target as Node)) setOpen(false);
    };
    window.addEventListener('pointerdown', close);
    window.addEventListener('keydown', close);
    return () => {
      window.removeEventListener('pointerdown', close);
      window.removeEventListener('keydown', close);
    };
  }, [open]);
  return (
    <div ref={ref} className="relative">
      <Button
        variant="soft"
        className="size-10 px-0"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        aria-haspopup="menu"
        aria-label="Menu"
        title="Menu"
      >
        <span aria-hidden>☰</span>
      </Button>
      <AnimatePresence>
        {open && (
          <motion.ul
            role="menu"
            initial={{ opacity: 0, y: -6, scale: 0.96 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={{ opacity: 0, y: -6, scale: 0.96 }}
            className="absolute top-full right-0 z-30 mt-2 flex w-56 flex-col gap-0.5 rounded-3xl bg-white p-2 shadow-float"
          >
            {MENU.map((m) => (
              <li key={m.id} role="none">
                <button
                  type="button"
                  role="menuitem"
                  onClick={() => {
                    setOpen(false);
                    openPanel(m.id);
                  }}
                  className="flex w-full items-center gap-2 rounded-2xl px-3 py-2 text-left font-bold hover:bg-rose-50 focus:bg-rose-50 focus:outline-none"
                >
                  <span aria-hidden>{m.icon}</span>
                  {m.label}
                </button>
              </li>
            ))}
          </motion.ul>
        )}
      </AnimatePresence>
    </div>
  );
}

export function MainScreen() {
  const character = useApp((s) => s.character);
  const panel = useApp((s) => s.panel);
  const openPanel = useApp((s) => s.openPanel);
  const loadInventory = useApp((s) => s.loadInventory);
  const loadJournal = useApp((s) => s.loadJournal);
  const ai = useApp((s) => s.ai);
  const chatOpen = useChat((s) => s.open);
  const unread = useApp((s) => s.unreadNotifications);
  const decorMode = useWorldUi((s) => s.decorMode);

  useLifeLoop();

  useEffect(() => {
    void loadInventory().catch(() => undefined);
  }, [loadInventory]);

  // Le journal se relit quand une activité change (fin d'une activité, cadeau, action lancée) : simple lecture, sans IA.
  const activityId = character?.activity.id;
  useEffect(() => {
    if (activityId) void loadJournal().catch(() => undefined);
  }, [activityId, loadJournal]);

  if (!character) return null;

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
        <header className="pointer-events-none relative z-30 flex items-start justify-between gap-3 p-3 sm:p-4">
          <button
            type="button"
            onClick={() => openPanel('profile')}
            title={`${character.activity.label} · ${character.mood.label}`}
            className="pointer-events-auto flex items-center gap-2 rounded-full bg-white/60 py-1 pr-3.5 pl-1.5 shadow-soft backdrop-blur transition hover:bg-white/85 focus-visible:outline-2 focus-visible:outline-rose-400"
          >
            <span aria-hidden className="grid size-8 place-items-center rounded-full bg-white text-lg">
              {EXPRESSION_EMOJI[character.mood.expression]}
            </span>
            <span className="flex flex-col items-start leading-tight">
              <span className="font-extrabold text-rose-500">{character.name}</span>
              <span className="text-xs font-bold text-ink-soft">{character.mood.label}</span>
            </span>
          </button>
          <div className="pointer-events-auto flex gap-1.5">
            <Button
              variant="soft"
              className="relative size-10 px-0"
              onClick={() => openPanel('notifications')}
              aria-label={unread > 0 ? `Notifications (${unread} non lue${unread > 1 ? 's' : ''})` : 'Notifications'}
              title="Notifications"
            >
              <span aria-hidden>🔔</span>
              {unread > 0 && (
                <span
                  aria-hidden
                  className="absolute -top-1 -right-1 grid min-w-5 place-items-center rounded-full bg-rose-400 px-1 text-xs font-extrabold text-white"
                >
                  {unread > 9 ? '9+' : unread}
                </span>
              )}
            </Button>
            <MainMenu />
          </div>
        </header>

        <div className="relative z-10">
          <NarrationStrip />
        </div>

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
          {panel === 'appearance' && <AppearancePanel />}
          {panel === 'journal' && <JournalPanel />}
          {panel === 'gallery' && <GalleryPanel />}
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
