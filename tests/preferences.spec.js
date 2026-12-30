import {test,expect} from '@playwright/test';
import {mockCloud} from './cloud-fixture';

test('preferences categories preserve drafts, validate, cancel and save together',async({context,page})=>{
 await mockCloud(context);
 await context.route(/https:\/\/fonts\.(googleapis|gstatic)\.com\//,route=>route.abort());
 const errors=[];page.on('pageerror',error=>errors.push(error.message));
 const access={isAdmin:true,isEmployee:true,permissions:[]};
 let preferences={id:true,employee_rate:15,client_rate:10,commission_trigger:'manual',progress_mode:'percentage',currency:'INR',invoice_prefix:'INV',invoice_due_days:30,partial_payments:true,project_policy:'Standard terms',version:1};
 let saves=[],failSave=false;
 await context.route('**/rest/v1/rpc/work_access',r=>r.fulfill({json:access}));
 await context.route('**/rest/v1/rpc/admin_companies_dashboard',r=>r.fulfill({json:{rows:[],total:0}}));
 await context.route('**/rest/v1/rpc/work_context',r=>r.fulfill({json:{...access,people:[],projects:[],clients:[],roles:[],permissionCatalog:[],preferences}}));
 await context.route('**/rest/v1/rpc/work_save',async r=>{
  const body=r.request().postDataJSON();saves.push(body);
  if(failSave)return r.fulfill({status:400,json:{message:'Could not save preferences. Try again.'}});
  expect(body.p_kind).toBe('preferences');expect(body.p_record.version).toBe(preferences.version);
  preferences={...body.p_record,version:preferences.version+1};await r.fulfill({json:null});
 });
 await page.goto('/',{waitUntil:'domcontentloaded'});await page.getByLabel('Email address').fill('owner@example.com');await page.getByLabel('Password',{exact:true}).fill('test-password');await page.getByRole('button',{name:'Sign in',exact:true}).click();
 await page.getByRole('button',{name:'Preferences',exact:true}).click();
 await expect(page.getByRole('tab',{name:'Introduction commissions',exact:true})).toHaveAttribute('aria-selected','true');
 await expect(page.getByRole('dialog')).toHaveCount(0);await expect(page.getByRole('button',{name:'Edit preferences',exact:true})).toHaveCount(0);
 const save=page.getByRole('button',{name:'Save',exact:true}),cancel=page.getByRole('button',{name:'Cancel',exact:true});
 await expect(save).toBeDisabled();
 await page.getByLabel('Employee introduction commission (%)',{exact:true}).fill('20');
 await page.getByRole('tab',{name:'Projects and policy',exact:true}).click();await page.getByLabel('Default project policy / terms',{exact:true}).fill('Updated terms');
 await page.getByRole('tab',{name:'Introduction commissions',exact:true}).click();await expect(page.getByLabel('Employee introduction commission (%)',{exact:true})).toHaveValue('20');
 await cancel.click();await expect(page.getByLabel('Employee introduction commission (%)',{exact:true})).toHaveValue('15');await expect(save).toBeDisabled();expect(saves).toHaveLength(0);
 await page.getByRole('tab',{name:'Projects and policy',exact:true}).click();await expect(page.getByLabel('Default project policy / terms',{exact:true})).toHaveValue('Standard terms');await page.getByLabel('Project progress tracking',{exact:true}).selectOption('milestones');
 await page.getByRole('tab',{name:'Invoices and billing',exact:true}).click();await page.getByLabel('Currency (three-letter code)',{exact:true}).fill('usd');await page.getByLabel('Default payment term (days)',{exact:true}).fill('45');await page.getByRole('checkbox').uncheck();
 await page.getByRole('tab',{name:'Introduction commissions',exact:true}).click();await page.getByLabel('Employee introduction commission (%)',{exact:true}).fill('101');
 await page.getByRole('tab',{name:'Invoices and billing',exact:true}).click();await save.click();await expect(page.getByRole('tab',{name:'Introduction commissions',exact:true})).toHaveAttribute('aria-selected','true');expect(saves).toHaveLength(0);
 await page.getByLabel('Employee introduction commission (%)',{exact:true}).fill('18');await save.click();await expect(page.getByRole('status')).toHaveText('Preferences saved.');
 expect(saves[0].p_record).toMatchObject({employee_rate:18,client_rate:10,progress_mode:'milestones',currency:'USD',invoice_due_days:45,partial_payments:false,project_policy:'Standard terms',version:1});await expect(save).toBeDisabled();
 failSave=true;await page.getByLabel('Client introduction commission (%)',{exact:true}).fill('12');await save.click();await expect(page.getByRole('alert')).toContainText('Could not save');await expect(page.getByLabel('Client introduction commission (%)',{exact:true})).toHaveValue('12');await cancel.click();await expect(page.getByLabel('Client introduction commission (%)',{exact:true})).toHaveValue('10');
 failSave=false;await page.getByLabel('Client introduction commission (%)',{exact:true}).fill('11');await save.click();await expect(save).toBeDisabled();expect(saves.at(-1).p_record.version).toBe(2);
 await page.screenshot({path:'tmp/preferences-panel-desktop.png'});
 await page.getByRole('tab',{name:'Introduction commissions',exact:true}).focus();await page.keyboard.press('ArrowDown');await expect(page.getByRole('tab',{name:'Projects and policy',exact:true})).toBeFocused();await page.keyboard.press('End');await expect(page.getByRole('tab',{name:'Invoices and billing',exact:true})).toBeFocused();
 for(const viewport of [{width:768,height:800},{width:390,height:844}]){
  await page.setViewportSize(viewport);
  if(viewport.width===390)await page.getByRole('button',{name:'Collapse sidebar',exact:true}).click();
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
  await expect(page.getByLabel('Currency (three-letter code)',{exact:true})).toBeVisible();
  await save.scrollIntoViewIfNeeded();await expect(save).toBeInViewport();await expect(cancel).toBeInViewport();
  await page.screenshot({path:`tmp/preferences-panel-${viewport.width}.png`,fullPage:true});
 }
 await page.reload({waitUntil:'domcontentloaded'});await expect(page.getByRole('button',{name:'Preferences',exact:true})).toBeVisible();await page.getByRole('button',{name:'Preferences',exact:true}).click();await expect(page.getByLabel('Client introduction commission (%)',{exact:true})).toHaveValue('11');
 expect(errors).toEqual([]);
});
