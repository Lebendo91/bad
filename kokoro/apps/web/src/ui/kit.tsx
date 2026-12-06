import { AnimatePresence, motion } from 'motion/react';
import type { ButtonHTMLAttributes, InputHTMLAttributes, ReactNode } from 'react';
import { useEffect, useId } from 'react';

/** Petits composants d'interface : arrondis, pastel, lisibles. */

type Variant = 'primary' | 'soft' | 'ghost' | 'danger';
const VARIANTS: Record<Variant, string> = {
  primary: 'bg-rose-400 text-white shadow-soft hover:bg-rose-500 disabled:bg-rose-200',
  soft: 'bg-white/80 text-ink shadow-soft hover:bg-white disabled:opacity-50',
  ghost: 'bg-transparent text-ink-soft hover:bg-white/60 disabled:opacity-50',
  danger: 'bg-peach-100 text-rose-500 hover:bg-peach-200 disabled:opacity-50',
};

/** `compact` : plus serré sur petit écran (barre d'actions sur téléphone), normal au-delà. */
const SIZES = {
  md: 'gap-2 px-5 py-2.5',
  compact: 'gap-1.5 px-3 py-2 text-[0.95rem] sm:gap-2 sm:px-5 sm:py-2.5 sm:text-base',
} as const;

export function Button({
  variant = 'primary',
  size = 'md',
  className = '',
  ...props
}: ButtonHTMLAttributes<HTMLButtonElement> & { variant?: Variant; size?: keyof typeof SIZES }) {
  return (
    <button
      type="button"
      {...props}
      className={`inline-flex items-center justify-center rounded-full font-bold transition active:scale-95 disabled:cursor-not-allowed ${SIZES[size]} ${VARIANTS[variant]} ${className}`}
    />
  );
}

export function Field({ label, hint, ...props }: InputHTMLAttributes<HTMLInputElement> & { label: string; hint?: string }) {
  const id = useId();
  return (
    <label htmlFor={id} className="flex flex-col gap-1 text-sm font-bold text-ink-soft">
      {label}
      <input
        id={id}
        {...props}
        className="rounded-2xl border-2 border-lavender-100 bg-white px-4 py-2.5 text-base font-medium text-ink outline-none focus:border-lavender-300"
      />
      {hint && <span className="text-xs font-medium">{hint}</span>}
    </label>
  );
}

export function Card({ children, className = '' }: { children: ReactNode; className?: string }) {
  return <div className={`rounded-[var(--radius-bubble)] bg-white/85 p-5 shadow-soft backdrop-blur ${className}`}>{children}</div>;
}

export function Gauge({ label, value, color, icon }: { label: string; value: number; color: string; icon: string }) {
  const pct = Math.max(0, Math.min(100, value));
  return (
    <div className="flex items-center gap-2" title={`${label} : ${Math.round(pct)} %`}>
      <span aria-hidden className="w-5 text-center">
        {icon}
      </span>
      {/* Élément natif pour les lecteurs d'écran ; la barre dessinée à côté est purement visuelle. */}
      <meter className="sr-only" aria-label={label} min={0} max={100} low={20} value={Math.round(pct)} />
      <div aria-hidden className="h-2.5 flex-1 overflow-hidden rounded-full bg-white/70">
        <div
          className="h-full rounded-full transition-[width] duration-700"
          style={{ width: `${pct}%`, background: pct < 20 ? 'var(--color-rose-400)' : color }}
        />
      </div>
    </div>
  );
}

export function Chip({ children, className = '' }: { children: ReactNode; className?: string }) {
  return <span className={`inline-flex items-center gap-1 rounded-full bg-white/80 px-3 py-1 text-sm font-bold shadow-soft ${className}`}>{children}</span>;
}

export function ErrorText({ children }: { children: ReactNode }) {
  if (!children) return null;
  return (
    <p role="alert" className="rounded-2xl bg-peach-100 px-4 py-2 text-sm font-bold text-rose-500">
      {children}
    </p>
  );
}

/** Panneau qui glisse depuis le bas sans masquer tout le monde du personnage. */
export function Sheet({ open, title, onClose, children }: { open: boolean; title: string; onClose: () => void; children: ReactNode }) {
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose();
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, onClose]);
  return (
    <AnimatePresence>
      {open && (
        <motion.section
          role="dialog"
          aria-label={title}
          initial={{ y: '100%' }}
          animate={{ y: 0 }}
          exit={{ y: '100%' }}
          transition={{ type: 'spring', damping: 28, stiffness: 260 }}
          className="absolute inset-x-0 bottom-0 z-30 flex max-h-[72%] flex-col rounded-t-[2rem] bg-cream-50/95 shadow-float backdrop-blur"
        >
          <header className="flex items-center justify-between px-6 pt-4 pb-2">
            <h2 className="text-lg font-extrabold">{title}</h2>
            <Button variant="ghost" onClick={onClose} aria-label="Fermer" className="px-3">
              ✕
            </Button>
          </header>
          <div className="flex-1 overflow-y-auto px-6 pb-6">{children}</div>
        </motion.section>
      )}
    </AnimatePresence>
  );
}
