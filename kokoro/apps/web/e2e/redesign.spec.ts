import { expect, type Page, test } from '@playwright/test';

/** Compte neuf, personnage éclos : chaque test part d'une maison vierge. */
async function newCharacter(page: Page) {
  await page.goto('/');
  const email = `e2e-${Date.now()}-${Math.random().toString(36).slice(2, 8)}@example.test`;
  const statuses = await page.evaluate(async (email) => {
    const post = (url: string, body: object) =>
      fetch(url, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) }).then((r) => r.status);
    return [
      await post('/api/auth/register', { email, password: 'Kokoro-e2e-2026!', displayName: 'Lina', timezone: 'Europe/Paris' }),
      await post('/api/character/adopt', {}),
      await post('/api/character/hatch', { name: 'Mochi', pronoun: 'elle' }),
    ];
  }, email);
  expect(statuses).toEqual([201, 201, 200]);
  await page.reload();
  await page.getByRole('button', { name: 'Parler' }).waitFor();
  // Carte d'accueil (récompense du jour) : on la ferme si elle est là.
  const ok = page.getByRole('button', { name: "D'accord !" });
  if (await ok.isVisible().catch(() => false)) await ok.click();
}

async function openMenu(page: Page, item: string) {
  await page.getByRole('button', { name: 'Menu' }).click();
  await page.getByRole('menuitem', { name: item }).click();
  return page.getByRole('dialog', { name: item });
}

test('écran principal discret : le monde au centre, pas de jauges permanentes', async ({ page }) => {
  await newCharacter(page);
  await expect(page.locator('[title^="Faim"]')).toHaveCount(0);
  await expect(page.getByRole('navigation', { name: 'Interactions' })).toBeVisible();
  await expect(page.getByRole('navigation', { name: 'Pièces' })).toContainText('Chambre');
  // Les besoins restent consultables, dans le profil.
  await page.locator('header').getByRole('button', { name: /Mochi/ }).click();
  await expect(page.getByRole('dialog', { name: 'Profil' }).locator('[title^="Faim"]')).toHaveCount(1);
});

test('journal de vie, galerie et apparence', async ({ page }) => {
  await newCharacter(page);
  const journal = await openMenu(page, 'Journal de vie');
  await expect(journal.getByText('Mochi est arrivée dans la maison.')).toBeVisible();
  await page.keyboard.press('Escape');

  const gallery = await openMenu(page, 'Galerie des créations');
  await expect(gallery.getByText("n'a pas encore terminé de dessin")).toBeVisible();
  await page.keyboard.press('Escape');

  const appearance = await openMenu(page, 'Apparence');
  await expect(appearance.getByRole('button', { name: 'Robe de sorcière' })).toHaveAttribute('aria-pressed', 'true');
  const saved = page.waitForResponse((r) => r.url().endsWith('/api/character/appearance') && r.request().method() === 'PATCH');
  await appearance.getByRole('button', { name: 'Cheveux #F4B6C2' }).click();
  expect((await saved).status()).toBe(200);
  await expect(appearance.getByRole('button', { name: 'Cheveux #F4B6C2' })).toHaveAttribute('aria-pressed', 'true');
  // Le choix est enregistré côté serveur.
  const look = await page.evaluate(() =>
    fetch('/api/character')
      .then((r) => r.json())
      .then((d) => d.character.appearance.hairColor),
  );
  expect(look).toBe('#F4B6C2');
});

test('navigation entre les pièces : flèches et portes de la scène', async ({ page }) => {
  await newCharacter(page);
  const rooms = page.getByRole('navigation', { name: 'Pièces' });
  await expect(rooms).toContainText('Chambre');
  await rooms.getByRole('button', { name: /Aller voir : Atelier/ }).click();
  await expect(rooms).toContainText('Atelier');
  await expect(page.getByRole('button', { name: 'Suivre Mochi' })).toBeVisible();

  const canvas = await page.locator('canvas').boundingBox();
  if (!canvas) throw new Error('scène absente');
  if (canvas.width / canvas.height < 1.15) {
    // Portrait : la caméra cadre serré (portes hors champ) ; on revient avec la flèche.
    await rooms.getByRole('button', { name: /Aller voir : Chambre/ }).click();
  } else {
    // Paysage : toute la pièce est visible. Porte de droite de l'atelier → la chambre.
    await page.mouse.click(canvas.x + canvas.width - 12, canvas.y + canvas.height * 0.55);
  }
  await expect(rooms).toContainText('Chambre');
  // Revenir là où est le personnage reprend son suivi.
  await expect(page.getByRole('button', { name: 'Suivre Mochi' })).toHaveCount(0);
});

test("l'existant fonctionne toujours : conversation sans IA, câlin, cadeau, proposition, boutique", async ({ page }) => {
  await newCharacter(page);
  const ai = await page.evaluate(() => fetch('/api/ai/status').then((r) => r.json()));
  test.skip(ai.configured, 'ce parcours vérifie le mode sans IA');

  await page.getByRole('button', { name: 'Parler' }).click();
  await page.getByLabel('Ton message').fill('Coucou Mochi !');
  await page.getByLabel('Ton message').press('Enter');
  await expect(page.getByText("Réaction écrite à l'avance").first()).toBeVisible({ timeout: 10_000 });
  await page.getByRole('button', { name: 'Fermer la conversation' }).click();

  await page.getByRole('button', { name: 'Câlin' }).click();

  await page.getByRole('button', { name: 'Offrir un cadeau' }).click();
  await page
    .getByRole('dialog', { name: 'Offrir un cadeau' })
    .getByRole('button', { name: /Offrir Onigiri/ })
    .click();
  await expect(page.getByRole('dialog', { name: 'Offrir un cadeau' })).toHaveCount(0);
  await expect
    .poll(() =>
      page.evaluate(() =>
        fetch('/api/journal')
          .then((r) => r.json())
          .then((d) => d.entries.map((e: { text: string }) => e.text)),
      ),
    )
    .toContain('Mochi a reçu un cadeau : Onigiri.');

  await page.getByRole('button', { name: 'Proposer une activité' }).click();
  await expect(page.getByRole('menuitem', { name: 'Dessiner' })).toBeVisible();
  await page.getByRole('menuitem', { name: 'Dessiner' }).click();

  await page.getByRole('button', { name: 'Boutique' }).click();
  await page
    .getByRole('dialog', { name: 'Boutique' })
    .getByRole('button', { name: /Acheter Affiche de chat/ })
    .click();
  await expect(page.getByText('ajouté à ton inventaire')).toBeVisible();
});
