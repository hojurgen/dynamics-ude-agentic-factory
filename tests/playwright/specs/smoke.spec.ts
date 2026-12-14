import { expect } from '@playwright/test';
import { test, hasEnvironment, hasStorageState } from '../fixtures/auth';

test.skip(!hasEnvironment, 'FNO_BASE_URL is not set');

test('@smoke the UDE endpoint responds', async ({ page }) => {
  await page.goto('/?cmp=DAT', { waitUntil: 'domcontentloaded' });

  await expect(page).toHaveURL(
    /operations\..*dynamics\.com|login\.microsoftonline\.com/i,
    { timeout: 30_000 },
  );
});

test.describe('authenticated F&O UI', () => {
  test.skip(
    !hasStorageState,
    'FNO_STORAGE_STATE file not found; capture an authenticated session first',
  );

  test('@smoke the environment shell loads', async ({ page }) => {
    await page.goto('/?cmp=DAT');

    const navBar = page.locator('[data-dyn-controlname="NavigationBar"]');
    await expect(navBar).toBeVisible({ timeout: 45_000 });
    await expect(
      navBar.getByRole('button', { name: /Finance and Operations/i }),
    ).toBeVisible({ timeout: 45_000 });
  });

  test('@smoke All customers list page opens via deep link', async ({ page }) => {
    await page.goto('/?mi=CustTableListPage');

    await expect(page.locator('[data-dyn-form-name="CustTable"]')).toBeVisible({
      timeout: 45_000,
    });
    await expect(
      page.getByRole('heading', { name: /All customers/i }),
    ).toBeVisible({ timeout: 45_000 });
  });
});
