import type { ActivityKind } from '@kokoro/shared';
import { AnimatePresence, motion } from 'motion/react';
import { useEffect, useRef, useState } from 'react';
import { api } from '../lib/api.ts';
import { useChat } from '../lib/chatStore.ts';
import { useApp } from '../lib/store.ts';
import { useAction } from '../lib/useAction.ts';
import { useWorldUi } from '../lib/worldUi.ts';
import { SUGGESTIONS } from '../ui/items.ts';
import { ErrorText } from '../ui/kit.tsx';

/** Dock des gestes envers le personnage : parler, offrir, caresser, proposer une activité, acheter, décorer. */
export function ActionBar() {
  const openPanel = useApp((s) => s.openPanel);
  const setDecorMode = useWorldUi((s) => s.setDecorMode);
  const chatOpen = useChat((s) => s.open);
  const setChatOpen = useChat((s) => s.setOpen);
  const { busy, error, run: act } = useAction();
  const [suggesting, setSuggesting] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!suggesting) return;
    const close = (event: PointerEvent | KeyboardEvent) => {
      if (event instanceof KeyboardEvent ? event.key === 'Escape' : !menuRef.current?.contains(event.target as Node)) setSuggesting(false);
    };
    window.addEventListener('pointerdown', close);
    window.addEventListener('keydown', close);
    return () => {
      window.removeEventListener('pointerdown', close);
      window.removeEventListener('keydown', close);
    };
  }, [suggesting]);

  const suggest = (kind: ActivityKind) => {
    setSuggesting(false);
    void act(() => api.suggest(kind));
  };

  const dockButton = (icon: string, label: string, onClick: () => void, options: { pressed?: boolean; disabled?: boolean; menu?: boolean } = {}) => (
    <button
      type="button"
      onClick={onClick}
      disabled={options.disabled}
      aria-label={label}
      title={label}
      aria-pressed={options.pressed}
      aria-expanded={options.menu ? suggesting : undefined}
      aria-haspopup={options.menu ? 'menu' : undefined}
      className={`grid size-12 place-items-center rounded-full text-[1.35rem] transition active:scale-90 focus-visible:outline-2 focus-visible:outline-rose-400 disabled:opacity-50 ${
        options.pressed ? 'bg-rose-400 shadow-soft' : 'hover:-translate-y-0.5 hover:bg-white'
      }`}
    >
      <span aria-hidden>{icon}</span>
    </button>
  );

  return (
    <div className={`flex-col items-center gap-2 ${chatOpen ? 'hidden md:flex' : 'flex'}`}>
      {error && (
        <div className="pointer-events-auto w-full max-w-md">
          <ErrorText>{error}</ErrorText>
        </div>
      )}
      <div ref={menuRef} className="pointer-events-auto relative">
        {/* Dock d'icônes : discret, il laisse le monde au centre de l'écran. */}
        <nav
          className="flex items-center gap-0.5 rounded-full border border-white/70 bg-white/60 px-1.5 py-1 shadow-soft backdrop-blur"
          aria-label="Interactions"
        >
          {dockButton('💬', 'Parler', () => setChatOpen(!chatOpen), { pressed: chatOpen })}
          {dockButton('🎁', 'Offrir un cadeau', () => openPanel('inventory'))}
          {dockButton('🤲', 'Câlin', () => void act(() => api.pat()), { disabled: busy })}
          {dockButton('✨', 'Proposer une activité', () => setSuggesting((v) => !v), { disabled: busy, menu: true })}
          <span aria-hidden className="mx-1 h-6 w-px bg-ink/10" />
          {dockButton('🛍️', 'Boutique', () => openPanel('shop'))}
          {dockButton('🪄', 'Décorer', () => setDecorMode(true))}
        </nav>
        <AnimatePresence>
          {suggesting && (
            <motion.ul
              role="menu"
              initial={{ opacity: 0, y: 8, scale: 0.96 }}
              animate={{ opacity: 1, y: 0, scale: 1 }}
              exit={{ opacity: 0, y: 8, scale: 0.96 }}
              className="absolute bottom-full left-1/2 z-30 mb-2 grid w-[min(24rem,calc(100vw-1.5rem))] -translate-x-1/2 grid-cols-2 gap-1 rounded-3xl bg-white p-2 shadow-float"
            >
              {SUGGESTIONS.map((s) => (
                <li key={s.kind} role="none">
                  <button
                    type="button"
                    role="menuitem"
                    onClick={() => suggest(s.kind)}
                    className="flex w-full items-center gap-1.5 rounded-2xl px-2.5 py-2 text-left text-sm font-bold hover:bg-rose-50 focus:bg-rose-50 focus:outline-none"
                  >
                    <span aria-hidden>{s.icon}</span>
                    {s.label}
                  </button>
                </li>
              ))}
            </motion.ul>
          )}
        </AnimatePresence>
      </div>
    </div>
  );
}
