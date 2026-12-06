import { AnimatePresence, motion } from 'motion/react';
import { useEffect } from 'react';
import { useApp } from '../lib/store.ts';

/**
 * Bulle de manga au-dessus du personnage. `anchor` est la position de sa tête dans la scène
 * (coordonnées normalisées 0..1) ; la bulle reste toujours entièrement visible.
 */
export function SpeechBubble({ anchor = { x: 0.5, y: 0.32 } }: { anchor?: { x: number; y: number } }) {
  const bubble = useApp((s) => s.bubble);
  const say = useApp((s) => s.say);

  useEffect(() => {
    if (!bubble || bubble.streaming) return;
    // Le temps de lecture grandit avec le texte, dans des bornes raisonnables.
    const ms = Math.min(12_000, Math.max(4_000, 2_500 + bubble.text.length * 55));
    const id = window.setTimeout(() => say(null), ms);
    return () => window.clearTimeout(id);
  }, [bubble, say]);

  return (
    <AnimatePresence>
      {bubble && (
        <motion.button
          type="button"
          key={bubble.key}
          onClick={() => say(null)}
          initial={{ opacity: 0, scale: 0.6, y: 8 }}
          animate={{ opacity: 1, scale: 1, y: 0 }}
          exit={{ opacity: 0, scale: 0.85, y: -6 }}
          transition={{ type: 'spring', damping: 18, stiffness: 320 }}
          style={{ left: `clamp(8.5rem, ${anchor.x * 100}%, calc(100% - 8.5rem))`, bottom: `${(1 - anchor.y) * 100}%`, originY: 1, x: '-50%' }}
          className="absolute z-10 w-max max-w-[16rem] cursor-pointer rounded-[1.6rem] border-2 border-ink/10 bg-white px-4 py-2.5 text-left text-[0.95rem] leading-snug font-bold text-ink shadow-float"
          aria-live="polite"
          title="Toucher pour fermer"
        >
          {bubble.text}
          {bubble.source === 'script' && (
            <span className="ml-1.5 align-middle text-[0.7rem] font-bold text-lavender-500" title="Réplique écrite à l'avance, pas générée par l'IA">
              ✎
            </span>
          )}
          <span aria-hidden className="absolute -bottom-2.5 left-1/2 size-4 -translate-x-1/2 rotate-45 border-r-2 border-b-2 border-ink/10 bg-white" />
        </motion.button>
      )}
    </AnimatePresence>
  );
}
