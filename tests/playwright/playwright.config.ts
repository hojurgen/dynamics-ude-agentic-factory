import * as fs from 'node:fs';
import * as path from 'node:path';
import * as dotenv from 'dotenv';
import { defineConfig } from '@playwright/test';

const repoRoot = path.resolve(__dirname, '../..');

dotenv.config({ path: path.resolve(repoRoot, '.env.local'), quiet: true });

function resolveStorageStatePath(rawPath: string | undefined): string | undefined {
  const trimmed = rawPath?.trim();
  if (!trimmed) {
    return undefined;
  }
  let resolved: string;
  if (path.isAbsolute(trimmed)) {
    resolved = trimmed;
  } else {
    const normalized = trimmed.replace(/\\/g, '/').replace(/^\.\//, '');
    resolved = normalized.startsWith('tests/playwright/')
      ? path.resolve(repoRoot, normalized)
      : path.resolve(__dirname, normalized);
  }
  return fs.existsSync(resolved) ? resolved : undefined;
}

export default defineConfig({
  testDir: './specs',
  timeout: 60_000,
  retries: 0,
  reporter: [['list']],
  use: {
    baseURL: process.env.FNO_BASE_URL?.trim() || undefined,
    storageState: resolveStorageStatePath(process.env.FNO_STORAGE_STATE),
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
  },
});
