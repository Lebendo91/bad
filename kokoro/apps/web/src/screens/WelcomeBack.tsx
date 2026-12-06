import { ACTIVITIES } from '@kokoro/shared';
import { AnimatePresence, motion } from 'motion/react';
import { useApp } from '../lib/store.ts';
import { ACTIVITY_ICONS } from '../ui/items.ts';
import { Button } from '../ui/kit.tsx';

function formatAway(minutes: number): string {
  if (minutes < 90) return `${minutes} min`;
  const hours = Math.round(minutes / 60);
  if (hours < 48) return `${hours} h`;
  return `${Math.round(hours / 24)} jours`;
}

/** Ce qui s'est passé pendant l'absence, et la récompense du jour. Tout vient de la simulation. */
export function WelcomeBack() {
  const welcome = useApp((s) => s.welcome);
  const dismiss = useApp((s) => s.dismissWelcome);
  const name = useApp((s) => s.character?.name ?? '');
  const pronoun = useApp((s) => s.character?.identity.pronoun ?? 'iel');

  return (
    <AnimatePresence>
      {welcome && (
        <motion.aside
          role="dialog"
          aria-label="Pendant ton absence"
          initial={{ opacity: 0, y: -16, scale: 0.96 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={{ opacity: 0, y: -12, scale: 0.96 }}
          className="pointer-events-auto absolute inset-x-3 top-2 z-20 mx-auto max-w-md rounded-[var(--radius-bubble)] bg-white/95 p-5 shadow-float backdrop-blur"
        >
          {welcome.absence && (
            <>
              <h2 className="text-lg font-extrabold text-rose-500">Pendant ton absence ({formatAway(welcome.absence.awayMinutes)})</h2>
              {welcome.absence.highlights.length > 0 ? (
                <ul className="mt-2 space-y-1.5 text-[0.95rem] leading-snug">
                  {welcome.absence.highlights.map((line) => (
                    <li key={line} className="flex gap-2">
                      <span aria-hidden>✿</span>
                      <span>{line}</span>
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="mt-2 text-ink-soft">{name} a passé un moment tranquille, sans rien de particulier à raconter.</p>
              )}
              {welcome.absence.activities.length > 0 && (
                <ul className="mt-3 flex flex-wrap gap-1.5" aria-label="Activités pendant ton absence">
                  {welcome.absence.activities.slice(0, 8).map((a) => (
                    <li
                      key={a.kind}
                      className="rounded-full bg-cream-100 px-2.5 py-1 text-sm font-bold"
                      title={pastLabel(ACTIVITIES[a.kind].pastLabel, pronoun)}
                    >
                      <span aria-hidden>{ACTIVITY_ICONS[a.kind] ?? '•'}</span> ×{a.count}
                      <span className="sr-only"> : {pastLabel(ACTIVITIES[a.kind].pastLabel, pronoun)}</span>
                    </li>
                  ))}
                </ul>
              )}
              {welcome.absence.newNotifications > 0 && (
                <p className="mt-2 text-sm text-ink-soft">
                  {welcome.absence.newNotifications} nouvelle{welcome.absence.newNotifications > 1 ? 's' : ''} dans tes notifications 🔔
                </p>
              )}
            </>
          )}
          {welcome.reward && (
            <p className={`${welcome.absence ? 'mt-3' : ''} rounded-2xl bg-cream-100 px-3 py-2 font-bold`}>
              <span className="text-amber-500">+{welcome.reward.gained} ⭐</span> pour ta visite du jour
              {welcome.reward.streakDays > 1 && <> · {welcome.reward.streakDays} jours d'affilée !</>}
            </p>
          )}
          <div className="mt-4 flex justify-end">
            <Button onClick={dismiss}>D'accord !</Button>
          </div>
        </motion.aside>
      )}
    </AnimatePresence>
  );
}

/** Les libellés partagés portent des formes inclusives (« posé·e ») : on accorde selon le pronom. */
function pastLabel(label: string, pronoun: 'il' | 'elle' | 'iel'): string {
  if (pronoun === 'iel') return label;
  return label.replace(/(\p{L}+)·(\p{L}+)/gu, (_m: string, base: string, suffix: string) => (pronoun === 'il' ? base : base + suffix));
}
