import {defineConfig} from '@playwright/test';
export default defineConfig({
  testDir:'./tests',testMatch:'**/*.spec.js',timeout:180000,workers:1,
  use:{channel:'chrome',headless:true,baseURL:'http://127.0.0.1:5187',viewport:{width:1512,height:1050}},
  webServer:{command:'npm run dev -- --port 5187 --strictPort',url:'http://127.0.0.1:5187',reuseExistingServer:false,timeout:60000,
    env:{VITE_SUPABASE_URL:'https://career-desk-test.supabase.co',VITE_SUPABASE_PUBLISHABLE_KEY:'sb_publishable_test_key'}},
});
