# Categories, roles, statuses, and audit fields

Apply the pending migration [`202612180006_categories_roles_status_audit.sql`](supabase/migrations/202612180006_categories_roles_status_audit.sql), then deploy the matching frontend. No build, test, or live migration was run for this change.

## Active tables

| Table | Purpose |
| --- | --- |
| `profiles` | Private name, email, phone, picture path, and `role_id` |
| `roles` | Role names; add rows manually in Supabase and assign `profiles.role_id` |
| `companies` | Shared company details, creator ownership, and `category_id` |
| `company_categories` | Company types; Information Technology, Pharmacy, and Mechanical are seeded |
| `applications` | Private applications, with `application_status_id` referencing `application_statuses` |
| `application_statuses` | Status labels; existing statuses are seeded and existing applications are migrated |
| `contacts` | Each user's private company contacts |
| `references` | Each user's private company references |

Add more categories or application statuses directly in their Supabase tables. The category selector/filter and application-status dropdown load these lookup rows. A company has one category selection; the directory supports multiple company types.

`roles` is intentionally not seeded. Role assignment is manual and cannot be changed through the user's profile form. This change does not give roles extra permissions: creator-only company editing and private user-owned records remain enforced.

## Audit fields

`companies`, `applications`, `contacts`, and `references` have `created_at`, `created_by`, `updated_at`, and `updated_by`. Database triggers fill the authenticated actor and timestamps, preserve creation details on edits, and advance edit versions. These fields cannot be forged through the app.

Supabase SQL/Table Editor changes may not have an authenticated app-user identity. For those administrative edits, `updated_by` is null unless explicitly supplied as a profile ID.

## Removed tables/features

`imports`, `import_batches`, and `company_updates` are no longer active tables or frontend features. Existing rows are moved into the unexposed recovery schema so historical data is not erased. Company audit columns replace the history feature; they record creation and the latest edit, not a full event log.

Large files still save in small requests, with progress kept in the browser. Timed-out transactions are split into smaller requests. There is no stored upload job or receipt table. After an uncertain network failure, refresh before retrying; the request might already have committed. Completed requests remain saved.

Private deletions refresh immediately on the current device and reconcile on other devices through the periodic refresh. No replacement state/history table has been introduced.
