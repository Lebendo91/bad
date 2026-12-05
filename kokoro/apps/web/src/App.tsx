import { useEffect, useState } from 'react';
import { api, ApiError } from './lib/api.ts';
import { useApp } from './lib/store.ts';
import { AuthScreen } from './screens/AuthScreen.tsx';
import { HatchScreen } from './screens/HatchScreen.tsx';
import { MainScreen } from './screens/MainScreen.tsx';
import { Button, Card, ErrorText } from './ui/kit.tsx';

export function App() {
  const phase = useApp((s) => s.phase);
  const boot = useApp((s) => s.boot);
  const reducedMotion = useApp((s) => s.user?.settings.reducedMotion ?? false);

  useEffect(() => {
    void boot();
  }, [boot]);

  useEffect(() => {
    document.documentElement.classList.toggle('reduce-motion', reducedMotion);
  }, [reducedMotion]);

  switch (phase) {
    case 'loading':
      return <p className="grid h-full place-items-center font-bold text-ink-soft">Chargement…</p>;
    case 'offline':
      return (
        <main className="grid h-full place-items-center p-6">
          <Card className="text-center">
            <p className="mb-3 font-bold">Le serveur KOKORO ne répond pas.</p>
            <Button onClick={() => void boot()}>Réessayer</Button>
          </Card>
        </main>
      );
    case 'auth':
      return <AuthScreen />;
    case 'adopt':
      return <AdoptScreen />;
    case 'egg':
      return <HatchScreen />;
    case 'alive':
      return <MainScreen />;
  }
}

function AdoptScreen() {
  const setCharacter = useApp((s) => s.setCharacter);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  return (
    <main className="grid h-full place-items-center bg-gradient-to-b from-rose-100 to-cream-100 p-6">
      <Card className="max-w-sm text-center">
        <h1 className="mb-2 text-2xl font-extrabold text-rose-500">Un œuf t'attend</h1>
        <p className="mb-4 text-ink-soft">Personne ne sait encore qui dort dedans. Sa personnalité, ses goûts et ses rêves lui appartiendront.</p>
        <ErrorText>{error}</ErrorText>
        <Button
          disabled={busy}
          onClick={async () => {
            setBusy(true);
            try {
              setCharacter((await api.adopt()).character);
            } catch (e) {
              setError(e instanceof ApiError ? e.message : 'Une erreur est survenue.');
            } finally {
              setBusy(false);
            }
          }}
        >
          Recueillir l'œuf
        </Button>
      </Card>
    </main>
  );
}
