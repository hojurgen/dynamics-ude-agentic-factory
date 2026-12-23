import { expect } from '@playwright/test';
import {
  test,
  hasEnvironment,
  hasStorageState,
  assertRequiredPrereq,
  assertNotRedirectedToEntraLogin,
} from '../fixtures/auth';

test.beforeEach(() => {
  assertRequiredPrereq(
    hasEnvironment,
    'FNO_BASE_URL is not set. Set FNO_BASE_URL in .env.local or your environment.',
  );
});

// Reachability probe only (not an authenticated application health check).
test('@smoke @unauth the UDE endpoint responds (HTTP < 500, no network failure)', async ({
  page,
}) => {
  const response = await page.goto('/?cmp=DAT', {
    waitUntil: 'domcontentloaded',
  });

  expect(
    response,
    'Expected an HTTP response from the UDE endpoint (no network failure)',
  ).not.toBeNull();
  expect(
    response!.status(),
    `Expected UDE endpoint HTTP status < 500, got ${response!.status()}`,
  ).toBeLessThan(500);
  await expect(page).toHaveURL(
    /operations\..*dynamics\.com|login\.microsoftonline\.com/i,
    { timeout: 30_000 },
  );
});

test.describe('authenticated F&O UI', () => {
  test.beforeEach(() => {
    assertRequiredPrereq(
      hasStorageState,
      'FNO_STORAGE_STATE file not found. Capture an authenticated session under tests/playwright/.auth/ and set FNO_STORAGE_STATE.',
    );
  });

  test('@smoke the environment shell loads', async ({ page }) => {
    await page.goto('/?cmp=DAT');
    assertNotRedirectedToEntraLogin(page);

    const navBar = page.locator('[data-dyn-controlname="NavigationBar"]');
    await expect(navBar).toBeVisible({ timeout: 45_000 });
    await expect(
      navBar.getByRole('button', { name: /Finance and Operations/i }),
    ).toBeVisible({ timeout: 45_000 });
  });

  test('@smoke All customers list page opens via deep link', async ({ page }) => {
    await page.goto('/?mi=CustTableListPage');
    assertNotRedirectedToEntraLogin(page);

    await expect(page.locator('[data-dyn-form-name="CustTable"]')).toBeVisible({
      timeout: 45_000,
    });
    await expect(
      page.getByRole('heading', { name: /All customers/i }),
    ).toBeVisible({ timeout: 45_000 });
  });
});
