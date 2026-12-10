// But : ouvrir chaque tableau de bord de Kibana dans un navigateur, vérifier que tous ses panneaux affichent des
// données, et en faire une capture. Échec si un panneau manque, est vide ou en erreur.
// Lancé par scripts/elk/elk_captures.sh (image Playwright, réseau d'ELK). Compte : microcrm_viewer, lecture seule.
import { chromium } from '@playwright/test';

const kibana = 'https://kibana:5601';
const dashboards = JSON.parse(process.env.DASHBOARDS);
const browser = await chromium.launch();
// Le certificat vient de l'autorité locale de l'installation, que Chromium ne connaît pas. La vérification du
// certificat de Kibana est éprouvée ailleurs (scripts/elk/elk_check.py, T02).
const context = await browser.newContext({ ignoreHTTPSErrors: true, viewport: { width: 1600, height: 1500 } });
const page = await context.newPage();
const failures = [];

await page.goto(`${kibana}/login`);
try {
  await page.locator('input[name="username"]').waitFor({ timeout: 120_000 });
} catch (error) {
  // La page affichée à la place du formulaire explique l'échec.
  await page.screenshot({ path: '/captures/echec-connexion.png' });
  console.error(`Page affichée : ${page.url()} : ${(await page.locator('body').innerText()).slice(0, 500)}`);
  throw error;
}
await page.locator('input[name="username"]').fill('microcrm_viewer');
await page.locator('input[name="password"]').fill(process.env.VIEWER_PASSWORD);
await page.getByRole('button', { name: 'Log in' }).click();
await page.waitForURL((url) => !url.pathname.startsWith('/login'), { timeout: 120_000 });

for (const { id, panels, since } of dashboards) {
  await page.goto(`${kibana}/app/dashboards#/view/${id}?_g=(time:(from:${since},to:now))`);
  try {
    await page.waitForFunction(
      (expected) => {
        const found = [...document.querySelectorAll('[data-test-subj="embeddablePanel"]')];
        const loading = document.querySelector('[data-test-subj="embeddablePanelLoadingIndicator"]');
        return found.length === expected && !loading && !document.querySelector('[data-render-complete="false"]');
      },
      panels,
      { timeout: 150_000 },
    );
  } catch {
    failures.push(`${id} : les ${panels} panneaux ne se sont pas affichés`);
  }
  await page.waitForTimeout(6_000);
  const texts = await page.locator('[data-test-subj="embeddablePanel"]').allInnerTexts();
  console.log(`${id} : ${texts.length} panneaux affichés sur ${panels}`);
  if (texts.length !== panels) failures.push(`${id} : ${texts.length} panneaux au lieu de ${panels}`);
  texts.forEach((text, rank) => {
    if (/no results found|no data|error|could not|unable to/i.test(text.replace(/4xx et 5xx|Erreurs/g, ''))) {
      failures.push(`${id}, panneau ${rank + 1} vide ou en erreur : ${text.slice(0, 160).replace(/\s+/g, ' ')}`);
    }
  });
  await page.screenshot({ path: `/captures/${id}.png`, fullPage: true });
}
await browser.close();
if (failures.length) {
  console.error(`ÉCHEC:\n- ${failures.join('\n- ')}`);
  process.exit(1);
}
console.log('OK: tous les panneaux affichent des données');
