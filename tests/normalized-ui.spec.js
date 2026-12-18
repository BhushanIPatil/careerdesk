import {test,expect} from '@playwright/test';
import {mockCloud,signIn,USER_ID} from './cloud-fixture';

test('multiple applications, references and private profile pictures work in their own modules',async({context,page})=>{
 const state=await mockCloud(context);await signIn(page);
 await page.getByRole('button',{name:'Add company',exact:true}).click();
 let dialog=page.getByRole('dialog');await dialog.getByLabel('Company',{exact:true}).fill('Normalized company');
 await dialog.getByLabel('Target role').fill('Frontend Engineer');await dialog.getByLabel('Application status').selectOption('Applied');
 await dialog.getByRole('button',{name:'Save company'}).click();await expect(dialog).toHaveCount(0);
 await page.getByRole('button',{name:'Companies',exact:true}).click();await page.getByRole('button',{name:'Edit Normalized company'}).click();
 await dialog.getByRole('button',{name:'New application',exact:true}).click();await dialog.getByLabel('Target role').fill('Backend Engineer');await dialog.getByLabel('Application status').selectOption('Interview');
 await dialog.getByRole('button',{name:'Contacts (0)',exact:true}).click();await dialog.getByRole('button',{name:'Add reference',exact:true}).click();
 await dialog.getByLabel('Name',{exact:true}).fill('Private referral');await dialog.getByLabel('Relationship').fill('Former colleague');await dialog.getByRole('button',{name:'Keep contact'}).click();
 await dialog.getByRole('button',{name:'Save company'}).click();await expect(dialog).toHaveCount(0);
 expect(state.applications.size).toBe(2);expect(state.references.size).toBe(1);expect(state.contacts.size).toBe(0);
 await page.getByRole('button',{name:'Applications',exact:true}).click();await expect(page.locator('.kanban-card')).toHaveCount(2);
 await page.getByRole('button',{name:'References',exact:true}).click();await expect(page.locator('tbody')).toContainText('Private referral');
 await page.getByRole('button',{name:'Users',exact:true}).click();await page.getByLabel('Phone number').fill('+91 9999999999');
 await page.getByLabel('Profile picture',{exact:true}).setInputFiles({name:'avatar.png',mimeType:'image/png',buffer:Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aX1sAAAAASUVORK5CYII=','base64')});
 await page.getByRole('button',{name:'Save profile'}).click();await expect(page.getByText('Your profile has been updated.',{exact:true})).toBeVisible();
 const profile=state.profiles.get(USER_ID);expect(profile.phone).toBe('+91 9999999999');expect(profile.email).toBe('owner@example.com');expect(profile.avatar_path).toMatch(new RegExp('^'+USER_ID+'/'));expect(state.files.size).toBe(1);
 await page.getByRole('button',{name:'User account'}).click();await expect(page.getByRole('menu')).toContainText('+91 9999999999');await expect(page.getByRole('button',{name:'User account'}).getByRole('img',{name:'Your profile picture'})).toBeVisible();
 await page.keyboard.press('Escape');await page.reload();await page.getByRole('button',{name:'Users',exact:true}).click();await expect(page.getByLabel('Phone number')).toHaveValue('+91 9999999999');
 await page.getByRole('button',{name:'Remove picture'}).click();await page.getByRole('button',{name:'Save profile'}).click();await expect(page.getByText('Your profile has been updated.',{exact:true})).toBeVisible();expect(state.profiles.get(USER_ID).avatar_path).toBe('');expect(state.files.size).toBe(0);
});
