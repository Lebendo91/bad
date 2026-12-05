import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import './styles.css';

function Placeholder() {
  return <main className="grid h-full place-items-center text-2xl font-extrabold text-rose-500">KOKORO</main>;
}

const root = document.getElementById('root');
if (!root) throw new Error('Élément #root introuvable');
createRoot(root).render(
  <StrictMode>
    <Placeholder />
  </StrictMode>,
);
