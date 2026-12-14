import { expect, type Locator, type Page } from '@playwright/test';

export const DEFAULT_FNO_COMPANY = 'DAT';
export const DEFAULT_FNO_TIMEOUT_MS = 45_000;

export interface OpenMenuItemOptions {
  company?: string;
  formName?: string | string[];
  timeout?: number;
}

/**
 * Returns a locator targeting an F&O control by its `data-dyn-controlname` attribute.
 */
export function control(page: Page, controlName: string): Locator {
  return page.locator(`[data-dyn-controlname="${controlName}"]`);
}

/**
 * Waits for F&O blocking overlays (`#ShellBlockingDiv`, `.blockingDiv`) to clear.
 */
export async function waitForFnoIdle(
  page: Page,
  timeout = DEFAULT_FNO_TIMEOUT_MS,
): Promise<void> {
  await expect(page.locator('#ShellBlockingDiv:visible')).toHaveCount(0, {
    timeout,
  });
  await expect(page.locator('.blockingDiv:visible')).toHaveCount(0, {
    timeout,
  });
}

/**
 * Navigates to a Dynamics 365 F&O menu item via deep link (`/?cmp=<company>&mi=<menuItemName>`),
 * waits for the shell navigation bar, optional target form, and blocking overlays to clear.
 */
export async function openMenuItem(
  page: Page,
  menuItemName: string,
  options: OpenMenuItemOptions = {},
): Promise<void> {
  const company = options.company ?? DEFAULT_FNO_COMPANY;
  const timeout = options.timeout ?? DEFAULT_FNO_TIMEOUT_MS;
  const params = new URLSearchParams({
    cmp: company,
    mi: menuItemName,
  });

  await page.goto(`/?${params.toString()}`);

  await expect(control(page, 'NavigationBar')).toBeVisible({ timeout });

  if (options.formName) {
    const formNames = Array.isArray(options.formName)
      ? options.formName
      : [options.formName];
    const formSelector = formNames
      .map((name) => `[data-dyn-form-name="${name}"]`)
      .join(', ');
    if (formSelector) {
      await expect(page.locator(formSelector).first()).toBeVisible({ timeout });
    }
  }

  await waitForFnoIdle(page, timeout);
}

/**
 * Generates a short synthetic per-run alphanumeric suffix for test records.
 */
export function uniqueSuffix(): string {
  const timestamp = Date.now().toString(36).slice(-5);
  const random = Math.random().toString(36).slice(2, 6);
  return `${timestamp}${random}`.toUpperCase();
}
