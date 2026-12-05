import { type FormEvent, useState } from 'react';
import { api, ApiError } from '../lib/api.ts';
import { useApp } from '../lib/store.ts';
import { Button, Card, ErrorText, Field } from '../ui/kit.tsx';

export function AuthScreen() {
  const [mode, setMode] = useState<'login' | 'register'>('register');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const boot = useApp((s) => s.boot);

  async function onSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    const email = String(form.get('email') ?? '');
    const password = String(form.get('password') ?? '');
    setBusy(true);
    setError(null);
    try {
      if (mode === 'register') {
        const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone;
        await api.register({ email, password, displayName: String(form.get('displayName') ?? ''), timezone });
      } else {
        await api.login({ email, password });
      }
      await boot();
    } catch (e) {
      setError(e instanceof ApiError ? e.message : 'Une erreur est survenue.');
    } finally {
      setBusy(false);
    }
  }

  return (
    <main className="grid min-h-full place-items-center bg-gradient-to-b from-rose-100 via-cream-100 to-lavender-100 p-6">
      <div className="w-full max-w-sm">
        <h1 className="mb-1 text-center text-5xl font-extrabold tracking-wide text-rose-500">KOKORO</h1>
        <p className="mb-6 text-center font-medium text-ink-soft">Un petit être et son monde, qui vit même quand tu n'es pas là.</p>
        <Card>
          <form className="flex flex-col gap-4" onSubmit={onSubmit}>
            {mode === 'register' && <Field label="Ton prénom ou pseudo" name="displayName" required maxLength={40} autoComplete="nickname" />}
            <Field label="E-mail" name="email" type="email" required autoComplete="email" />
            <Field
              label="Mot de passe"
              name="password"
              type="password"
              required
              minLength={mode === 'register' ? 8 : 1}
              autoComplete={mode === 'register' ? 'new-password' : 'current-password'}
              hint={mode === 'register' ? 'Au moins 8 caractères.' : undefined}
            />
            <ErrorText>{error}</ErrorText>
            <Button type="submit" disabled={busy}>
              {busy ? '…' : mode === 'register' ? 'Créer mon compte' : 'Me connecter'}
            </Button>
          </form>
          <Button variant="ghost" className="mt-3 w-full text-sm" onClick={() => setMode(mode === 'register' ? 'login' : 'register')}>
            {mode === 'register' ? "J'ai déjà un compte" : 'Créer un compte'}
          </Button>
        </Card>
      </div>
    </main>
  );
}
