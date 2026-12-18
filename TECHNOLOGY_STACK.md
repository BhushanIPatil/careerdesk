Current schema and lookup/audit changes: [SCHEMA_CHANGES.md](SCHEMA_CHANGES.md).

# CareerDesk: Technology and Privacy Guide

CareerDesk is a website built from a browser frontend and a Supabase backend. Vercel serves the website; Supabase handles authentication, the database, private images, and live updates.

## The technology stack

| Area | Technology | Its job |
| --- | --- | --- |
| Frontend | React 19, JavaScript/JSX, HTML, CSS | Builds the screens, forms, directory, application pipeline, and profile menu. |
| Development/build | Vite 7 | Runs the local website and prepares production files for Vercel. |
| Icons | Lucide React | Supplies interface icons. |
| Excel/CSV | SheetJS (`xlsx`) | Reads spreadsheets and generates Excel exports in the browser. |
| PDF | jsPDF and jsPDF AutoTable | Generate downloadable reports. |
| Backend connection | Supabase JavaScript client | Connects the browser to authenticated APIs, Storage, and change events. |
| Authentication | Supabase Auth | Manages signup, sign-in, sessions, email confirmation, and password reset. |
| Database | PostgreSQL on Supabase | Stores related companies, applications, contacts, references, profiles, and private application data. |
| Backend logic | PostgreSQL functions, written in SQL/PL/pgSQL | Enforce ownership, protect against stale edits, save related records, and process import batches. |
| Data access rules | PostgreSQL Row Level Security and restricted API permissions | Keep private records scoped to their user and allow only creators to edit companies. |
| File storage | Private Supabase Storage bucket | Stores profile pictures in each user's own folder. |
| Live updates | Supabase Realtime | Refreshes screens after relevant business-record changes. |
| Hosting | Vercel | Publishes the built frontend at a web address. |
| Source control | Git and, if used, GitHub | Track and store project code. Live user records remain in Supabase. |
| Development tools | Node.js 22+, npm, Supabase CLI | Install packages, run the app, test/build it, and apply database migrations. |
| Testing | Node test runner, PGlite, Playwright, Chrome | Check data behavior, SQL permissions, imports, and user workflows. |

There is no separately deployed Express or Django server. Supabase's database APIs and functions provide the application's backend. Node.js is used for development/build tools here; it is not a custom application server hosted on Vercel.

## Separate tables for separate responsibilities

| Business table | Contents | Access |
| --- | --- | --- |
| `profiles` | Name, email, phone, avatar path | Own account only; company creator names appear as company attribution. |
| `companies` | Shared company details and creator | Signed-in users can read company information; the creator manages it. |
| `applications` | Roles, statuses, dates, follow-ups, notes, additional private fields | Only the user who added the application. |
| `contacts` | Company contacts | Only the user who added the contact. |
| `references` | Company referrals/references | Only the user who added the reference. |

Lookup tables `roles`, `company_categories`, and `application_statuses` supply role/category/status IDs. There are no active import-job, import-batch, or company-update/history tables. Supabase also maintains its own Auth and Storage system tables.

The current model does not use `workspaces` or `directory_state`. Those were part of the previous snapshot/revision design. The migration archives former records in an unexposed recovery schema; the live app uses separate business tables and change events.

Core fields use regular database columns and foreign-key links. Flexible recognized company source fields use `companies.source_data`; unknown spreadsheet fields stay in private application `extra` data. Personal contacts, references, and applications are not embedded in shared company rows.

## How profile pictures are stored

The file lives in the private `profile-pictures` Storage bucket. The database keeps its path in `profiles.avatar_path`. For example:

```text
USER_ID/random-picture-id.png
```

Only the folder's owner can upload, read, change, or delete its files under the app's policies. The app requests a temporary signed URL to show the owner's image. The URL is a temporary access link; it is not stored in the profile row. Pictures are not included as binary content in JSON backups.

The name, email, phone, and image path are all part of `profiles`. The login email is copied from Supabase Auth and kept synchronized by a database trigger. The app cannot change it through the profile form.

## Required application variables

The complete app still needs just these two values:

```dotenv
VITE_SUPABASE_URL=https://YOUR_PROJECT.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_YOUR_KEY
```

| Value | What it means | Secret? |
| --- | --- | --- |
| Project URL | Your Supabase project's service address | No; browsers can see it. |
| Publishable key | Identifies the frontend when it connects | No; it is designed for browser use and does not grant administrator access. |

Put them in a local `.env`/`.env.local` file and Vercel's environment settings. Restart locally or rebuild/redeploy after changing them. **A `VITE_` variable can be included in downloaded browser code.** Login checks, database ownership rules, and Storage policies protect private records and files.

## What to keep secret

| Information | Where/how to handle it |
| --- | --- |
| Account passwords | Keep private; use the password-reset flow when needed. |
| Database password | Only for trusted administration/CLI prompts; never frontend code. |
| Supabase secret key (`sb_secret_...`) or legacy `service_role` key | Keep server/admin-only. This frontend does not need either. |
| Supabase personal access token | Used for CLI/admin access; never publish it. |
| GitHub/Vercel access tokens | Keep private; do not put them in browser variables. |
| SMTP password or email-provider API key | Configure in Supabase Auth email settings. |
| Session tokens and password-reset links | Treat as credentials; do not share them or browser storage dumps. |
| Signed profile-picture URLs | Temporary file-access links; do not publish them. |
| Backups, spreadsheets, and PDFs | May contain your private notes, contacts, referrals, and applications. Share intentionally. |

The `.gitignore` excludes local environment files. Review staged files before pushing; an already committed file stays tracked until removed from Git tracking. If a real secret leaks, revoke/rotate it in the relevant service; deleting its latest copy does not remove Git history.

## Public website content versus database data

Visitors can inspect downloaded JavaScript/CSS and assets in `public/`. The bundled `public/starter.xlsx` is therefore public website content. Never replace it with a private workbook containing personal contacts or notes.

Uploaded spreadsheet files are parsed in the browser; confirmed records are saved in the database. The uploaded workbook itself is not stored as a cloud file by this import flow. Profile images use the separate private Storage bucket.

Project administrators can administer the database and Storage service. Keep that privileged access separate from ordinary app accounts.

See [NORMALIZED_SCHEMA.md](NORMALIZED_SCHEMA.md) for the current model and upgrade steps, [USER_GUIDE.md](USER_GUIDE.md) for daily use, and [README.md](README.md) for local setup/deployment.
