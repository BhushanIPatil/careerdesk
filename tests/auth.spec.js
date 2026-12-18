import { test, expect } from '@playwright/test';
import { mockCloud, signIn } from './cloud-fixture';

test('registration, login errors, password reset, persisted session and sign out', async ({ context, page }) => {
  await mockCloud(context);
  await page.goto('/');
  await page.getByRole('button', { name: 'Create an account' }).click();
  await page.getByLabel('Full name').fill('Owner User');
  await page.getByLabel('Email address').fill('owner@example.com');
  await page.getByLabel('Password', { exact: true }).fill('test-password');
  await page.getByRole('button', { name: 'Create account', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('Check your email');
  await page.getByRole('button', { name: 'Back to sign in' }).click();
  await page.getByLabel('Password', { exact: true }).fill('wrong-password');
  await page.getByRole('button', { name: 'Sign in', exact: true }).click();
  await expect(page.getByRole('alert')).toContainText('Invalid login credentials');
  await page.getByRole('button', { name: 'Forgot password?' }).click();
  await page.getByRole('button', { name: 'Send reset link' }).click();
  await expect(page.getByRole('status')).toContainText('password-reset link');
  await page.getByRole('button', { name: 'Back to sign in' }).click();
  await page.getByLabel('Password', { exact: true }).fill('test-password');
  await page.getByRole('button', { name: 'Sign in', exact: true }).click();
  await expect(page.getByRole('button', { name: 'Add company', exact: true })).toBeEnabled();
  await page.reload();
  await expect(page.getByRole('button', { name: 'User account', exact: true })).toBeVisible();
  await page.goto('/reset-password');
  await page.getByLabel('New password').fill('new-password-123');
  await page.getByRole('button', { name: 'Update password' }).click();
  await expect(page.getByRole('button', { name: 'User account', exact: true })).toBeVisible();
  await page.getByRole('button', { name: 'User account', exact: true }).click();
  await page.getByRole('menuitem',{name:'Logout'}).click();
  await expect(page.getByRole('heading', { name: 'Welcome back' })).toBeVisible();
});

test('two independent devices receive changes and a stale draft cannot overwrite a newer edit', async ({ browser }) => {
  const a = await browser.newContext(), b = await browser.newContext();
  try {
    const state = await mockCloud(a); await mockCloud(b, state);
    const one = await a.newPage(), two = await b.newPage();
    await signIn(one); await signIn(two);
    await one.getByRole('button', { name: 'Add company', exact: true }).click();
    await one.getByLabel('Company', { exact: true }).fill('Shared company');
    await one.getByRole('button', { name: 'Save company' }).click();
    await expect(one.getByRole('dialog')).toHaveCount(0);
    await expect(two.locator('.metric').first()).toContainText('1');
    for (const page of [one, two]) {
      await page.getByRole('button', { name: 'Companies', exact: true }).click();
      await page.getByRole('button', { name: 'Edit Shared company' }).click();
    }
    await one.getByLabel('My notes').fill('Newer edit from device A');
    await one.getByRole('button', { name: 'Save company' }).click();
    await expect(one.getByRole('dialog')).toHaveCount(0);
    await two.getByLabel('My notes').fill('Stale edit from device B');
    await two.getByRole('button', { name: 'Save company' }).click();
    await expect(two.getByRole('alert')).toContainText('changed on another device');
    await expect(two.getByLabel('My notes')).toHaveValue('Stale edit from device B');
    expect([...state.applications.values()].some(a=>a.notes==='Newer edit from device A')).toBe(true);
    await two.getByRole('button', { name: 'Cancel', exact: true }).click();
    await two.getByRole('button', { name: 'Edit Shared company' }).click();
    await expect(two.getByLabel('My notes')).toHaveValue('Newer edit from device A');
  } finally { await a.close(); await b.close(); }
});

test('failed database setup shows retry and keeps editing disabled', async ({ context, page }) => {
  await mockCloud(context);
  await context.route('**/rest/v1/rpc/directory_companies', route => route.fulfill({ status: 404, contentType: 'application/json', body: JSON.stringify({ code: 'PGRST202' }) }));
  await page.goto('/');
  await page.getByLabel('Email address').fill('owner@example.com');
  await page.getByLabel('Password', { exact: true }).fill('test-password');
  await page.getByRole('button', { name: 'Sign in', exact: true }).click();
  await expect(page.getByRole('alert')).toContainText('SQL migration');
  await expect(page.getByRole('button', { name: 'Add company', exact: true })).toBeDisabled();
  await expect(page.getByRole('button', { name: 'Retry connection' })).toBeVisible();
});
