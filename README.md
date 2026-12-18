# Career Desk — Supabase + Vercel

Your existing React + Vite Career Desk app, with an authenticated Supabase backend. The original directory, dashboard, application pipeline, contact editor, Excel/CSV import, Excel/PDF exports, and JSON backups are preserved. The bundled starter workbook contains your 17,874-company directory.

## 1. Create the Supabase backend

1. Create a Supabase project.
2. Open **SQL Editor → New query**. Paste and run the entire file `supabase/migrations/202612180001_career_desk.sql` once. Alternatively, apply it with the Supabase CLI migration workflow. Do not rerun the initial migration against an already initialized database.
3. Under **Authentication → Providers**, enable Email authentication. Keep email confirmation enabled. Set a minimum password length of at least 8 characters.
4. Under **Authentication → URL Configuration**, set **Site URL** to your final Vercel URL, for example `https://career-desk.vercel.app`. Add these exact redirect URLs:
   - `https://career-desk.vercel.app`
   - `https://career-desk.vercel.app/reset-password`
   - `http://localhost:5173`
   - `http://localhost:5173/reset-password`
5. Copy your **Project URL** and **publishable key** from Supabase's project connection/API settings. A legacy `anon` key also works. You do not need to provide a database password, service-role key, or Supabase secret key to this frontend.
6. Configure an SMTP provider in Supabase Auth for reliable confirmation/password-reset emails in production. Supabase's default email sender has delivery restrictions and limits; test both confirmation and password reset before sharing the app.

The migration creates private `companies` and `workspaces` tables, owner-only read policies, authenticated transactional save/delete functions, and a Realtime publication entry for workspace revisions. If live notifications are disabled in your project, enable `workspaces` under the `supabase_realtime` publication. Polling every 60 seconds and refreshing when the tab becomes visible also reconcile missed events.

## 2. Run locally

Requires Node.js 22 or later.

```powershell
npm ci
Copy-Item .env.example .env.local
```

Fill `.env.local` locally:

```dotenv
VITE_SUPABASE_URL=https://YOUR_PROJECT.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

```powershell
npm run dev -- --host localhost
```

Open `http://localhost:5173`. Create an account, confirm the email, and sign in. Missing environment settings show a setup screen instead of an unusable workspace. Database/network errors show a retry action.

These two Vite variables are public connection settings and are included in the browser bundle. Account access is enforced by Supabase Auth and database policies. Never put a service-role key, secret key, database password, or SMTP password in any `VITE_` variable. `.env*` files are gitignored except `.env.example`.

## 3. Deploy manually to Vercel

1. Upload this project to your own Git repository, then import it in Vercel. Use this folder as the project root.
2. Choose **Vite** as the framework. Install command: `npm ci`. Build command: `npm run build`. Output directory: `dist`. Choose Node.js 22 or later.
3. Add `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` to the deployment environment. Set them separately for Preview deployments if you use those. Vite embeds values at build time: redeploy after any environment change.
4. Deploy. `vercel.json` provides SPA routing (including password-reset links) and security headers.
5. Update Supabase's Site URL and redirect allowlist to the actual deployed URL as described above. Add custom-domain URLs too if you use one. Only allow preview URLs that you trust.
6. Sign in on two devices with the **same account**. A saved edit, contact, import, or deletion should appear in the other device's open workspace.

You can also deploy from this folder with the Vercel CLI. A static `dist` build still needs the environment variables set before building, plus an initialized Supabase project. This project has not been published and contains no real credentials.

## Import and migration

- **Excel/CSV:** Click Import Excel, select the worksheet, review the preview, and confirm. Unknown columns are preserved in Source data. Matching companies are enriched while existing notes, application status, and contacts are retained. Exports include a separate Contacts worksheet; importing that workbook restores its contacts too.
- **Bundled directory:** On an empty dashboard, click Load company list, review, then import. The workbook is a source directory bundled with the frontend; your personal account data is never written into it.
- **Original local app:** In the old app/browser, choose Data & backups → Download full backup. In this app, sign in, then choose Restore backup and select that JSON file. **Restore replaces the signed-in account's cloud data on every device.** Download a current backup first if needed. Excel import is a merge alternative.
- **Exports:** Download Excel for spreadsheets, PDF for a report, or full JSON for a complete restore.
- The frontend accepts spreadsheets up to 40 MB and at most 100,000 rows, and backups up to 100 MB. The backend accepts at most 100,000 records per save. Actual Supabase request/statement limits still apply to very large workspaces. Imports and restores use one transaction: a failed operation does not leave a partial import or an emptied workspace. Split an oversized spreadsheet into smaller merge imports if your project's limits reject it; keep a large restore as one operation.

## Data model and synchronization

Each company is stored as one JSONB record scoped to the authenticated user's ID, preserving the original spreadsheet columns, nested contacts, and existing backup format. IDs are text so backups from the original app remain compatible. The database primary key is `(user_id, id)`; two accounts can safely import the same IDs. Account deletion cascades to its company records and revision row.

Reads use keyset pagination in 500-row pages, so a large directory is not truncated by Supabase's usual response row limit. A workspace revision is checked before and after loading; changed snapshots are retried. Unchanged workspaces reuse the in-memory snapshot after a small revision check.

Writes lock the user's revision row and compare the revision from the loaded workspace or opened editor. A stale editor or restore is rejected, preserving unsaved changes for review. Refresh and reopen the company/import before trying again. Any change anywhere in the same workspace can invalidate an open editor; this conservative check prevents silent overwrites. Each import/restore emits one revision update for Realtime, rather than one event per company.

An internet connection is required. The app does not queue offline writes. A browser stores the login session; company data lives in Supabase and is held in memory while signed in. Sign out on shared devices. Signing out clears the local session on that device, leaving other signed-in devices active.

Direct table mutations are intentionally revoked from browser roles. If you add another client, use the supplied RPCs and keep the same revision rules. The RPCs obtain ownership from `auth.uid()` and verify the expected user ID to prevent queued work from being applied after an account switch.

## Verification

```powershell
npm test
npm run test:e2e
npm run build
```

- Node tests cover import/merge/backup behavior and paginated cloud reads.
- Database integration tests execute the actual migration in an embedded PostgreSQL engine (PGlite): full 17,874-row imports, account isolation, anonymous/direct-write denial, forged ownership, stale edits, and rollback of invalid restores.
- Browser tests use Chrome and a simulated Supabase HTTP/WebSocket service. They cover login/signup/reset UI, session persistence, two independent device contexts, live changes, stale drafts, setup errors, and the complete directory/contact/import/export/restore workflow.
- These tests do not validate your hosted project's credentials, SMTP delivery, publication configuration, or deployed redirects. After configuring Supabase, verify email confirmation, a password-reset email link, and two-device syncing against the real project.

Documentation: [Supabase password authentication](https://supabase.com/docs/guides/auth/passwords), [Row Level Security](https://supabase.com/docs/guides/database/postgres/row-level-security), [Postgres Changes](https://supabase.com/docs/guides/realtime/postgres-changes).
#   c a r e e r d e s k  
 