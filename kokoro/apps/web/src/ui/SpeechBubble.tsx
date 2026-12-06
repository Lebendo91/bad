import { AnimatePresence, motion } from 'motion/react';
import { useEffect } from 'react';
import { useApp } from '../lib/store.ts';
import { ArtworkImage } from './ArtworkImage.tsx';

/**
 * Bulle de manga. Elle se place au-dessus de son conteneur, un point d'ancrage de taille nulle que
 * la scène garde sur la tête du personnage. `elsewhere` nomme la pièce où il se trouve quand on en
 * regarde une autre : la bulle dit alors d'où vient la voix.
 */
export function SpeechBubble({ elsewhere }: { elsewhere?: string | null }) {
  const bubble = useApp((s) => s.bubble);
  const say = useApp((s) => s.say);
  const name = useApp((s) => s.character?.name);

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
          style={{ originY: 1, x: '-50%' }}
          className="absolute bottom-3 left-0 w-max max-w-[16rem] cursor-pointer rounded-[1.6rem] border-2 border-ink/10 bg-white px-4 py-2.5 text-left text-[0.95rem] leading-snug font-bold text-ink shadow-float"
          aria-live="polite"
          title="Toucher pour fermer"
        >
          {elsewhere && (
            <span className="mb-0.5 block text-xs font-bold text-ink-soft">
              {name} · depuis {elsewhere}
            </span>
          )}
          {bubble.text}
          {bubble.artwork && (
            <span className="mt-2 block rounded-lg bg-[#e9d3b0] p-1 shadow-soft">
              <ArtworkImage artwork={bubble.artwork} className="w-full" />
            </span>
          )}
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
