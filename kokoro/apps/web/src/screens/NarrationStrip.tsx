import { AnimatePresence, motion } from 'motion/react';
import { useEffect, useRef, useState } from 'react';
import { useApp } from '../lib/store.ts';
import { JOURNAL_ICONS } from './lifePanels.tsx';

/** Une ligne de narration reste lisible ce temps-là, puis s'efface (le journal garde tout). */
const VISIBLE_MS = 9000;
/** À l'ouverture, on ne raconte que ce qui est récent. */
const FRESH_MS = 3 * 3_600_000;

/**
 * Petite zone de narration : la dernière ligne du journal de vie apparaît quand quelque chose de
 * notable vient de se passer, puis s'efface. Toucher la ligne ouvre le journal complet.
 */
export function NarrationStrip() {
  const latest = useApp((s) => s.journal[0]);
  const notice = useApp((s) => s.notice);
  const serverTime = useApp((s) => s.character?.serverTime);
  const openPanel = useApp((s) => s.openPanel);
  const shownEntry = useRef<string | null>(null);
  const [line, setLine] = useState<{ key: string; icon: string; text: string } | null>(null);

  // Nouvelle ligne du journal (à l'ouverture, seulement si elle est récente).
  useEffect(() => {
    if (!latest || latest.id === shownEntry.current) return;
    const first = shownEntry.current === null;
    shownEntry.current = latest.id;
    const age = serverTime ? Date.parse(serverTime) - Date.parse(latest.at) : 0;
    if (first && age > FRESH_MS) return;
    setLine({ key: latest.id, icon: JOURNAL_ICONS[latest.kind], text: latest.text });
  }, [latest, serverTime]);

  // Ligne ponctuelle (action lancée pendant la conversation).
  useEffect(() => {
    if (notice) setLine({ key: `notice:${notice.key}`, icon: notice.icon, text: notice.text });
  }, [notice]);

  useEffect(() => {
    if (!line) return;
    const id = window.setTimeout(() => setLine(null), VISIBLE_MS);
    return () => window.clearTimeout(id);
  }, [line]);

  return (
    <div aria-live="polite" className="pointer-events-none flex justify-center px-3">
      <AnimatePresence>
        {line && (
          <motion.button
            key={line.key}
            type="button"
            onClick={() => openPanel('journal')}
            initial={{ opacity: 0, y: -6 }}
            animate={{ opacity: 1, y: 0 }}
            exit={{ opacity: 0, y: -4 }}
            transition={{ duration: 0.4 }}
            title="Ouvrir le journal"
            className="pointer-events-auto flex max-w-[min(32rem,100%)] items-center gap-2 rounded-2xl border border-[#e4d3b8] bg-[#fffaf0]/90 px-3.5 py-1.5 text-left text-sm font-bold text-ink italic shadow-soft backdrop-blur-sm"
          >
            <span aria-hidden className="not-italic">
              {line.icon}
            </span>
            <span className="line-clamp-2">{line.text}</span>
          </motion.button>
        )}
      </AnimatePresence>
    </div>
  );
}
