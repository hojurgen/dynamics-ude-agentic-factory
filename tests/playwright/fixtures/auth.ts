import * as fs from 'node:fs';
import * as path from 'node:path';
import { expect, test as base, type Page } from '@playwright/test';

const playwrightRoot = path.resolve(__dirname, '..');
const repoRoot = path.resolve(playwrightRoot, '../..');

function resolveStorageStatePath(rawPath: string | undefined): string | undefined {
  const trimmed = rawPath?.trim();
  if (!trimmed) {
    return undefined;
  }
  if (path.isAbsolute(trimmed)) {
    return trimmed;
  }
  const normalized = trimmed.replace(/\\/g, '/').replace(/^\.\//, '');
  if (normalized.startsWith('tests/playwright/')) {
    return path.resolve(repoRoot, normalized);
  }
  return path.resolve(playwrightRoot, normalized);
}

// Auth state is saved to git-ignored `tests/playwright/.auth/` (e.g. via VS Code's
// integrated browser session or a local interactive sign-in) and referenced by FNO_STORAGE_STATE.
export const test = base.extend({});
export const hasEnvironment = Boolean(process.env.FNO_BASE_URL?.trim());

const resolvedStorageState = resolveStorageStatePath(process.env.FNO_STORAGE_STATE);
export const hasStorageState = Boolean(resolvedStorageState && fs.existsSync(resolvedStorageState));

const strictFlag = process.env.PLAYWRIGHT_STRICT?.trim().toLowerCase();
export const isStrictMode = strictFlag === '1' || strictFlag === 'true';

const warnedPrereqs = new Set<string>();

/**
 * Enforces a test prerequisite inside a test or `beforeEach` hook.
 * - When `PLAYWRIGHT_STRICT=1` (or `true`), throws an actionable Error so pre-merge /
 *   release verification never silently passes with 0 failures.
 * - In default local developer mode, logs a warning and skips the test.
 */
export function assertRequiredPrereq(condition: boolean, message: string): void {
  if (condition) {
    return;
  }
  if (isStrictMode) {
    throw new Error(`[PLAYWRIGHT_STRICT] ${message}`);
  }
  if (!warnedPrereqs.has(message)) {
    warnedPrereqs.add(message);
    console.warn(
      `[playwright] Skipping test (set PLAYWRIGHT_STRICT=1 to fail instead): ${message}`,
    );
  }
  test.skip(true, message);
}

const ENTRA_LOGIN_URL_PATTERN = /^https?:\/\/login\.microsoftonline\.com\b/i;

/**
 * Fails immediately with an actionable message if F&O bounced the browser to Entra ID login,
 * avoiding opaque 45s locator timeouts when `FNO_STORAGE_STATE` has expired.
 */
export function assertNotRedirectedToEntraLogin(page: Page): void {
  const currentUrl = page.url();
  expect(
    currentUrl,
    'Session expired / redirected to Entra login — refresh FNO_STORAGE_STATE',
  ).not.toMatch(ENTRA_LOGIN_URL_PATTERN);
}
