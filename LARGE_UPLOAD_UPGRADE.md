> Historical guide: this documents an earlier migration stage. Use [NORMALIZED_SCHEMA.md](NORMALIZED_SCHEMA.md) for the current multi-user tables, private profiles/images, and batched merge-import behavior.

# Enable large uploads in CareerDesk

This update fixes the large `save_companies` request that can fail with error `57014`: "canceling statement due to statement timeout."

## What changed

- Imports and backup restores upload in small requests: at most 200 companies and normally at most 256 KB of record JSON per batch. A single larger record can use its own batch, up to 512 KB per company.
- A timed-out batch is automatically divided into smaller batches. Temporary network failures are retried with the same batch ID so a repeated request cannot add duplicate records.
- The screen shows how many workspace records have uploaded and lets you cancel before publishing begins.
- Uploaded records stay hidden until all batches finish. Publishing switches the account to the completed dataset in one short database operation.
- Existing records remain visible during upload. A failed or cancelled upload does not publish a partial directory or partially replace a backup.
- A merge import uploads a complete resulting workspace, including existing companies and edits. Its progress count can therefore be larger than the number of companies in the uploaded spreadsheet.
- Old copies and cancelled uploads are removed in small background requests while the app remains open. Closing the tab pauses this work; opening the workspace later resumes cleanup. Abandoned unfinished uploads expire after 24 hours and become eligible for cleanup.

Uploading a hidden copy temporarily uses additional database storage, and Supabase's Table Editor may show both active and retired records until cleanup finishes. The application shows only the active records.

The later [Shared Directory and Users upgrade](SHARED_DIRECTORY_UPGRADE.md) adds user profiles and shared notifications, bringing the current application table count to five.

## 1. Apply the new database migration

Your existing database must already have the original CareerDesk migration. For the upgrade, apply the new file:

[`supabase/migrations/202612180002_large_uploads.sql`](supabase/migrations/202612180002_large_uploads.sql)

From the VS Code terminal in the linked CareerDesk folder:

```powershell
npx supabase db push --remote
```

Review the pending migration list before confirming. If the original migration is already tracked as applied, only the new migration should be pending.

Alternatively, paste the new SQL file into Supabase's SQL Editor and run it once. Use one migration workflow consistently: applying SQL manually does not automatically update the CLI's migration history. If you previously ran the original SQL manually and the CLI tries to create those tables again, resolve that migration-history mismatch before pushing; do not reset the database.

The upgrade preserves existing company records, adds dataset identifiers, and creates one private `company_uploads` table to track upload sessions. At this migration stage, CareerDesk has **three application tables**: `companies`, `workspaces`, and `company_uploads`.

## 2. Deploy the updated frontend

Push the updated source to your Git repository, then deploy it through your existing Vercel workflow. The two environment variables stay the same; no additional secret is needed.

Apply the database upgrade before asking users to use the new uploader. An older frontend can still edit individual companies after the migration, but its bulk uploads/restores will receive a message asking for the updated app.

## 3. Verify it

1. Refresh the deployed website so it loads the updated code.
2. Import your large workbook and watch the upload count advance.
3. Wait for the upload, publishing, and workspace reload to finish.
4. Check the company count and a few records, including contacts and personal notes.
5. Check a second signed-in device to confirm it sees the completed workspace.

Keep the tab open while uploading. Cancellation stops between requests, so the current small request may need to finish first. The cancel button disappears once publishing begins.

If another device changes the workspace during an upload, publishing is rejected to protect the newer data. Refresh and retry the import against the latest workspace.

If the final publishing response cannot be confirmed because the connection failed, refresh before retrying: the server may already have completed the operation. Repeating the same finalization request is safe, and unfinished uploads remain hidden.

## Limits and recovery

- Spreadsheets: up to 40 MB and 100,000 rows per import.
- Full workspace snapshots: up to 100,000 company records, including existing records retained by a merge.
- JSON backup files: up to 100 MB, subject to the workspace and per-company limits above.
- Retry does not resume across a page reload; retrying the file starts a new hidden upload. Previously confirmed active records remain available.
- The update does not remove Supabase's resource limits. If even one small request repeatedly times out, check database load and project capacity before retrying.

The fix does not raise global database timeouts or require administrator credentials in the frontend. The publishable key and the same account ownership checks are used throughout.

## Validation included in the project

Automated tests exercise the actual SQL upgrade in an embedded PostgreSQL database, preserve records from the original schema, and verify full-directory batches, private staging, retries, rollback of invalid batches, conflicting edits, empty restores, and bounded cleanup. Browser tests simulate Supabase responses to check progress, timeout recovery, cancellation, and normal app workflows.

These tests do not measure your hosted Supabase project's capacity. Apply the migration and verify an import against your configured project after deployment.
