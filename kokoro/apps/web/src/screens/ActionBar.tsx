import type { ActivityKind } from '@kokoro/shared';
import { AnimatePresence, motion } from 'motion/react';
import { useEffect, useRef, useState } from 'react';
import { api } from '../lib/api.ts';
import { useChat } from '../lib/chatStore.ts';
import { useApp } from '../lib/store.ts';
import { useAction } from '../lib/useAction.ts';
import { useWorldUi } from '../lib/worldUi.ts';
import { SUGGESTIONS } from '../ui/items.ts';
import { Button, ErrorText } from '../ui/kit.tsx';

/** Les gestes envers le personnage : parler, offrir, caresser, proposer une activité, acheter, décorer. */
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

  return (
    <div className={`flex-col items-center gap-2 ${chatOpen ? 'hidden md:flex' : 'flex'}`}>
      {error && (
        <div className="pointer-events-auto w-full max-w-md">
          <ErrorText>{error}</ErrorText>
        </div>
      )}
      <div ref={menuRef} className="pointer-events-auto relative">
        <nav className="grid grid-cols-3 gap-1.5 sm:flex sm:flex-wrap sm:justify-center sm:gap-2" aria-label="Interactions">
          <Button size="compact" variant={chatOpen ? 'primary' : 'soft'} onClick={() => setChatOpen(!chatOpen)} aria-pressed={chatOpen}>
            <span aria-hidden>💬</span> Parler
          </Button>
          <Button size="compact" variant="soft" onClick={() => openPanel('inventory')}>
            <span aria-hidden>🎁</span> Offrir
          </Button>
          <Button size="compact" variant="soft" disabled={busy} onClick={() => void act(() => api.pat())}>
            <span aria-hidden>🤲</span> Câlin
          </Button>
          <Button size="compact" variant="soft" disabled={busy} onClick={() => setSuggesting((v) => !v)} aria-expanded={suggesting} aria-haspopup="menu">
            <span aria-hidden>✨</span> Proposer
          </Button>
          <Button size="compact" variant="soft" onClick={() => openPanel('shop')}>
            <span aria-hidden>🛍️</span> Boutique
          </Button>
          <Button size="compact" variant="soft" onClick={() => setDecorMode(true)}>
            <span aria-hidden>🎨</span> Décorer
          </Button>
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
