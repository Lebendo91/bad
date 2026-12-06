import { useEffect } from 'react';
import { useApp } from '../lib/store.ts';

const timeFormat = new Intl.DateTimeFormat('fr-FR', { weekday: 'long', hour: '2-digit', minute: '2-digit' });

/** Notifications dans l'application : moments marquants survenus pendant l'absence. */
export function NotificationsPanel() {
  const notifications = useApp((s) => s.notifications);
  const pollFeed = useApp((s) => s.pollFeed);
  const markRead = useApp((s) => s.markNotificationsRead);

  useEffect(() => {
    void pollFeed()
      .then(markRead)
      .catch(() => undefined);
  }, [pollFeed, markRead]);

  if (notifications.length === 0) return <p className="py-6 text-center text-ink-soft">Rien de neuf pour l'instant.</p>;
  return (
    <ul className="flex flex-col gap-2 pt-1">
      {notifications.map((n) => (
        <li key={n.id} className={`rounded-3xl p-3 shadow-soft ${n.readAt ? 'bg-white/70' : 'bg-white ring-2 ring-rose-200'}`}>
          <p className="font-extrabold leading-tight">{n.title}</p>
          <p className="text-sm">{n.body}</p>
          <p className="mt-1 text-xs text-ink-soft">{timeFormat.format(new Date(n.createdAt))}</p>
        </li>
      ))}
    </ul>
  );
}
