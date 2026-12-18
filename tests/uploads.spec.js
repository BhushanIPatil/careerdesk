import { test, expect } from '@playwright/test';
import { mockCloud, signIn } from './cloud-fixture';

async function importCSV(page, count) {
  const csv = 'Company,Website\n' + Array.from({ length: count }, (_, i) => `Upload ${i},https://upload-${i}.example`).join('\n');
  await page.locator('input[type=file][accept=".xlsx,.xls,.csv"]').setInputFiles({ name: 'large.csv', mimeType: 'text/csv', buffer: Buffer.from(csv) });
  await expect(page.getByText(`${count.toLocaleString('en-US')} companies ready to import`)).toBeVisible();
  await page.getByRole('button', { name: 'Import companies', exact: true }).click();
}

test('large upload shows progress, shrinks timed-out requests, and preserves existing records', async ({ context, page }) => {
  const state = await mockCloud(context); state.maxBatchRows = 50;
  state.rows.set('existing', { id: 'existing', name: 'Existing company', notes: 'Keep my edits', status: 'Interview', contacts: [] });
  await signIn(page);
  await importCSV(page, 501);
  await expect(page.getByRole('progressbar', { name: 'Upload progress' })).toBeVisible();
  await expect(page.getByText(/501 added/)).toBeVisible({ timeout: 30000 });
  await expect(page.locator('.metric').first()).toContainText('502');
  expect([...state.applications.values()].find(a=>a.company_id==='existing').notes).toBe('Keep my edits');
  expect(state.confirmedRows).toBe(501);
});

test('a failed later batch retains completed batches and allows a clean retry', async ({ context, page }) => {
  const state = await mockCloud(context); state.failAfterRows = 200;
  state.rows.set('existing', { id: 'existing', name: 'Existing company', status: 'Applied', contacts: [] });
  await signIn(page); await importCSV(page, 501);
  await expect(page.getByRole('alert')).toContainText('test company record is invalid');
  expect(state.companies.size).toBe(201);
  
  state.failAfterRows = null;
  await page.getByRole('button', { name: 'Import companies', exact: true }).click();
  await expect(page.getByText(/301 added/)).toBeVisible();
  expect(state.companies.size).toBe(502);
});

test('cancel during upload keeps confirmed records and stops remaining batches', async ({ context, page }) => {
  const state = await mockCloud(context); state.appendDelay = 300;
  await signIn(page); await importCSV(page, 1000);
  await expect(page.getByRole('button', { name: 'Cancel upload' })).toBeVisible();
  await page.getByRole('button', { name: 'Cancel upload' }).click();
  await expect(page.getByRole('alert')).toContainText('Import cancelled');
  expect(state.companies.size).toBeLessThan(1000);expect([...state.uploads.values()][0].cancelled).toBe(true);
});
