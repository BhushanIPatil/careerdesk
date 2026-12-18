# CareerDesk — React, Supabase, and Vercel

CareerDesk is a multi-user company directory and personal job-search tracker. Company details are shared with signed-in users; only their creator can edit or archive them. Applications, contacts, references, account contact details belong to their respective users.

Latest changes: [categories, roles, statuses, and audit fields](SCHEMA_CHANGES.md). Builds, tests, and migration execution are manual for this update.

Read [NORMALIZED_SCHEMA.md](NORMALIZED_SCHEMA.md) for the current tables, privacy rules, profile pictures, migration details, and the explanation of why the former workspace/state tables were removed. [USER_GUIDE.md](USER_GUIDE.md) covers everyday use; [TECHNOLOGY_STACK.md](TECHNOLOGY_STACK.md) explains the technologies and credentials.

## Current data model

| Business table | Purpose |
| --- | --- |
| `profiles` | Own name, synchronized login email, phone, and private avatar file path |
| `roles` | Manually added roles referenced by profiles.role_id |
| `company_categories` | Company types referenced by companies.category_id |
| `application_statuses` | Status labels referenced by applications.application_status_id |
| `companies` | Shared company fields, creator, edit version, and archive status |
| `applications` | Multiple private applications per user/company, including status, dates, notes, and extra imported fields |
| `contacts` | Private company contacts |
| `references` | Private referrals/references |

Imports use stateless bounded requests; there are no active import bookkeeping or company history tables. Images live in the private Supabase Storage bucket `profile-pictures`. Supabase Auth manages login credentials in its own system tables.

There is no active `workspaces` or `directory_state` table. The upgrade keeps former records in an unexposed recovery schema; the running application uses the normalized tables above.

## 1. Configure Supabase

1. Create or open your Supabase project.
2. Apply SQL files in `supabase/migrations` in filename order. On an existing database, apply only pending files. The latest file is `202612180006_categories_roles_status_audit.sql`; apply earlier pending files first.
3. If you use the linked Supabase CLI, run:

   ```powershell
   npx supabase db push --remote
   ```

4. If you apply migrations manually in SQL Editor, run each file once and keep CLI migration history consistent before switching workflows. Do not reset a live database or rerun the initial create-table migration.
5. Enable Email authentication. Keep confirmation enabled and set appropriate password rules; the registration form requires at least eight characters.
6. Set the Auth Site URL to your deployed origin. Add that origin and its `/reset-password` URL to the allowed redirect URLs. For local development, also allow `http://localhost:5173` and `http://localhost:5173/reset-password`.
7. Configure production authentication email delivery in Supabase's SMTP settings and verify confirmation/password-reset links.

The migrations set database permissions, profile email synchronization, the private picture bucket, and Storage policies. Keep the new schema and matching frontend deployment together. Pause edits/imports during the schema upgrade and keep a backup first.

## 2. Run locally

Requires Node.js 22 or later.

```powershell
npm ci
```

Set these values in a local `.env` or `.env.local` file if not already configured:

```dotenv
VITE_SUPABASE_URL=https://YOUR_PROJECT.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_KEY
```

Then run:

```powershell
npm run dev -- --host localhost
```

Open `http://localhost:5173`, create an account, confirm the email if enabled, and sign in. Restart the development server after changing environment values.

## 3. Deploy manually to Vercel

1. Push the project to your Git repository and import it in Vercel.
2. Choose Vite, Node.js 22 or later, install command `npm ci`, build command `npm run build`, and output directory `dist`.
3. Set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` in the target Vercel environment before building.
4. Deploy. `vercel.json` provides SPA routing, including the reset-password page, and response security headers.
5. Update Supabase Auth's Site URL/redirect allowlist to the actual deployed URL, including any custom domain. Redeploy after changing Vite environment values.

Both application variables are public browser connection settings. Never put a service-role key, `sb_secret_` key, database password, access token, or SMTP password in frontend code or a `VITE_` variable. Local `.env` files are gitignored, but files previously committed remain tracked until removed from Git tracking.

## Import, export, and backup

- Import `.xlsx`, `.xls`, or `.csv`, choose the company worksheet, review the preview, and confirm. The bundled directory contains 17,874 companies.
- Matching company imports enrich missing fields while keeping existing personal edits. Creator-only company editing is enforced in the database. Unknown columns stay in private application extra fields.
- Large imports use row- and byte-bounded batches, shrink timed-out requests, and split transaction timeouts into smaller requests. Every confirmed batch is saved. Cancellation or a later failure keeps earlier confirmed batches; refresh and retry safely.
- A backup restore merges records. It does not delete records missing from the backup or replace another user's data. Version-1 JSON backups remain supported; version-2 includes multiple applications.
- Excel exports contain Companies, Contacts, and Applications sheets; references are marked in the Contacts Type column. PDF provides a readable report. JSON is the most complete backup for additional private fields.
- Spreadsheets are limited to 40 MB and 100,000 rows per import; JSON backup files to 100 MB. The uploader also bounds individual bundles and requests. Hosted Supabase resource limits still apply.

## Profiles and pictures

Users manages the current user's display name, phone, email display, and photo. `profiles.email` is synchronized from Auth and read-only in the form. Other users' full profiles are not exposed. A company creator's display name is used as contribution attribution.

Pictures are JPEG/PNG/WebP files of at most 5 MB. They are stored under the user's ID in a private bucket; `profiles.avatar_path` stores the path. The app displays them through temporary signed links. Do not publish those links. JSON backups do not contain image files.

## Synchronization and edit safety

Realtime listens to actual company changes and owner-filtered private inserts/updates. Private deletions are reconciled on other devices by periodic refresh; the current device refreshes immediately. Visible tabs also refresh approximately once a minute and after reconnecting.

Company/application row versions and private collection checks reject stale saves. There is no global directory revision counter or per-user workspace snapshot. An internet connection is required; offline edits are not queued.

Archiving a company hides it from the active directory while preserving every user's existing private history. Application deletion affects only the current user's application and keeps company contacts and references.

## Verification

```powershell
npm test
npm run test:e2e
npm run build
```

Database tests execute the actual migration chain in an embedded PostgreSQL engine and simulate Storage tables/policies. They cover data conversion, profile privacy/email sync, private images, creator-only changes, separate application/contact/reference/update ownership, multiple applications, stale edits, bounded imports, and receipt retries. Historical migration tests remain to validate earlier upgrades.

Browser tests simulate Supabase HTTP/WebSocket services and cover the complete directory workflow, two-user privacy, profile pictures, references, multiple applications, private updates, authentication, imports, exports, and phone layouts. They do not verify your hosted database capacity, Storage service, SMTP delivery, or deployment configuration. Check those against your Supabase project after migration and deployment.
