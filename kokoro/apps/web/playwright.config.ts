import { defineConfig, devices } from '@playwright/test';

/**
 * Parcours de bout en bout dans un vrai navigateur, contre l'application qui tourne déjà
 * (`npm run dev:server` et `npm run dev:web`). Chaque test crée son propre compte : à lancer de
 * préférence avec une base dédiée (DATABASE_URL du serveur), pas avec la base de développement.
 */
export default defineConfig({
  testDir: './e2e',
  timeout: 90_000,
  fullyParallel: false,
  workers: 1,
  reporter: 'list',
  use: {
    baseURL: process.env.E2E_BASE_URL ?? 'http://localhost:5173',
    trace: 'off',
  },
  projects: [
    { name: 'desktop', use: { ...devices['Desktop Chrome'], viewport: { width: 1280, height: 720 } } },
    { name: 'mobile', use: { ...devices['Pixel 7'] } },
  ],
});
