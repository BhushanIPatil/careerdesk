import {test,expect} from '@playwright/test';
import {mockCloud,signIn,USER_ID} from './cloud-fixture';

test('different accounts share company details while tracking stays private and users can manage their profile',async({browser})=>{
  const a=await browser.newContext(),b=await browser.newContext();
  try{
    const state=await mockCloud(a);
    state.rows.set('shared-company',{id:'shared-company',name:'Community company',website:'https://community.example',status:'Interview',notes:'Alice private note',contacts:[{id:'alice-contact',name:'Private recruiter'}],extra:{Secret:'Private extra'}});
    const bobId='22222222-2222-4222-8222-222222222222';
    await mockCloud(b,state,{id:bobId,email:'bob@example.com',name:'Bob Member'});
    const one=await a.newPage(),two=await b.newPage();await signIn(one);await signIn(two,'bob@example.com');
    await two.getByRole('button',{name:'Companies',exact:true}).click();
    await two.getByRole('button',{name:'Edit Community company'}).click();
    const dialog=two.getByRole('dialog');
    await expect(dialog.getByLabel('Company',{exact:true})).toBeDisabled();
    await expect(dialog.getByLabel('My notes')).toHaveValue('');
    await expect(dialog.getByLabel('Application status')).toHaveValue('Not applied');
    await expect(dialog.getByRole('button',{name:'Delete',exact:true})).toBeDisabled();
    await dialog.getByLabel('My notes').fill('Bob private application note');
    await dialog.getByLabel('Application status').selectOption('Applied');
    await dialog.getByRole('button',{name:'Save company'}).click();await expect(dialog).toHaveCount(0);
    expect([...state.applications.values()].some(a=>a.user_id===bobId&&a.company_id==='shared-company')).toBe(true);
    expect([...state.applications.values()].find(a=>a.user_id===USER_ID).notes).toBe('Alice private note');
    await two.reload();await two.getByRole('button',{name:'Companies',exact:true}).click();
    await two.getByRole('button',{name:'Edit Community company'}).click();
    await expect(two.getByLabel('My notes')).toHaveValue('Bob private application note');
    await two.getByRole('button',{name:'Cancel',exact:true}).click();
    await two.getByRole('button',{name:'Users',exact:true}).click();
    await expect(two.locator('.member-grid')).not.toContainText('Owner User');
    await expect(two.locator('.member-grid')).toContainText('Bob Member');
    await expect(two.locator('.member-grid')).not.toContainText('owner@example.com');
    await two.getByLabel('Display name').fill('Robert Member');
    await two.getByRole('button',{name:'Save profile'}).click();
    await expect(two.getByRole('status')).toContainText('profile has been updated');
    await two.getByRole('button',{name:'User account'}).click();
    const menu=two.getByRole('menu',{name:'User account menu'});
    await expect(menu).toContainText('Robert Member');await expect(menu).toContainText('bob@example.com');
    await menu.getByRole('menuitem',{name:'Reset password'}).click();
    await expect(menu.getByRole('status')).toContainText('Password reset email sent');
    await two.keyboard.press('Escape');await expect(menu).toHaveCount(0);
    await expect(two.getByRole('button',{name:'User account'})).toBeFocused();
    await one.getByRole('button',{name:'Companies',exact:true}).click();
    await one.getByRole('button',{name:'Edit Community company'}).click();
    await expect(one.getByLabel('Company',{exact:true})).toBeEnabled();
    await expect(one.getByLabel('My notes')).toHaveValue('Alice private note');
  }finally{await a.close();await b.close();}
});

test('account menu remains usable on a phone-sized screen',async({context,page})=>{
  await page.setViewportSize({width:390,height:844});await mockCloud(context);await signIn(page);
  await page.getByRole('button',{name:'User account'}).click();
  const menu=page.getByRole('menu');await expect(menu).toBeVisible();
  const box=await menu.boundingBox();expect(box.x).toBeGreaterThanOrEqual(0);expect(box.x+box.width).toBeLessThanOrEqual(390);
  await expect(menu.getByRole('menuitem',{name:'Reset password'})).toBeVisible();
  await menu.getByRole('menuitem',{name:'Logout'}).click();
  await expect(page.getByRole('heading',{name:'Welcome back'})).toBeVisible();
});
