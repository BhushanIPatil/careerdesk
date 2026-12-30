# Private company records

Apply pending migrations in order, including `supabase/migrations/202612180014_private_company_records.sql` and `202612180015_hardcoded_company_options.sql`, then deploy the matching frontend. For a linked project, use `npx supabase db push --remote`. These changes have been tested locally; they do not apply themselves to your hosted database.

## Storage and access

Each company belongs to `companies.created_by`. Row-level security and every directory RPC restrict access to that user, including administrators using the company module. Company lists, searches, filters, dashboard totals, exports, backups, and realtime subscriptions use the same ownership rule.

The company record now stores:

| Column | Contents |
| --- | --- |
| `contacts` | JSON array of contacts, including LinkedIn connections |
| `references` | JSON array of referrals and references |
| `applications` | JSON array preserving multiple applications, dates, methods, notes, and imported extra fields |
| `application_status` | Current status, synchronized with the most recently updated application; `Not applied` when there are no applications |

Migration 015 drops `application_statuses` and `company_categories` and removes the lookup RPC. Category labels are saved directly in `companies.category`, with `category_id` retained as a stable numeric option code for filters and older spreadsheets. Application status remains on the company and its JSON application history. Profiles, roles, and the independent project workspace retain their existing purposes. Applications, contacts, and references can still be viewed through their existing screens, but all edits now persist to the company row.

Dropdown options are hardcoded in `src/company-options.js`, with matching fixed SQL validation functions in migration 015:

- Categories: Information Technology, Pharmacy, Mechanical. A company can also have no category.
- Statuses: Not applied, Shortlisted, Applied, In progress, Interview, Offer, Rejected, Withdrawn.

The migration preserves existing category labels and remaps known option codes by label. If historical records contain custom labels outside these fixed lists, select a supported option when editing them. Status/category tables are dropped without cascading deletion of company records or archived application history.

The RPC response and backup format remain compatible: `contacts` in the response combines the contact and reference arrays, distinguished by `kind`, and `applications` contains the full history. Company versions protect the aggregate from stale edits, application versions protect deletion, and list tokens protect contact removals and application merges. Restore merges without removing records absent from the backup.

## Existing data

The migration runs in a transaction and locks the affected tables during conversion. Each creator keeps their company and their own application/contact/reference history. If another user previously tracked that shared company, the migration creates a private company copy owned by that user and moves only that user's history into its JSON fields. This preserves existing progress without exposing one user's people or notes to another. Shared companies a user never tracked disappear from that user's directory.

The former `applications`, `contacts`, and `references` tables move to `careerdesk_company_archive`. That schema is outside the public API, has no authenticated/anonymous access, and its tables are removed from realtime. They are retained for recovery and are no longer read or written by the running application. Previous migrations are historical and must not be edited or rerun on an existing database.

Archive/restore continues to work on whole company records. Archival hides the company from the active directory while retaining its history for the owner.

## Verification

`npm test` includes a PostgreSQL-compatible migration test that upgrades existing multi-user data, checks direct table and RPC isolation, exercises JSON storage and status updates, and verifies conflicts, contact removal, multiple applications, restore, atomic batches, and archival. `npm run build` checks the frontend bundle.
