import * as fs from 'node:fs';
import * as path from 'node:path';
import { test as base } from '@playwright/test';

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
