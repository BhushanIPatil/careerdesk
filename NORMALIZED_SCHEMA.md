# CareerDesk: Current Schema

The current lookup/audit update is documented in [SCHEMA_CHANGES.md](SCHEMA_CHANGES.md). Apply pending migrations through `202612180006_categories_roles_status_audit.sql` and deploy the corresponding frontend manually.

| Table | Purpose |
| --- | --- |
| `profiles` | Private name, email, phone, picture path, and `role_id` |
| `roles` | Manually managed user role names |
| `companies` | Shared company details, creator ownership, and `category_id` |
| `company_categories` | Company types used in the selector and directory filter |
| `applications` | Private application records using `application_status_id` |
| `application_statuses` | Application status lookup rows |
| `contacts` | User-owned private company contacts |
| `references` | User-owned private company references |

There are eight active application tables. There is no active workspace, directory-state, import-job, import-batch, or company-update/history table. Existing removed-model data is kept only in the unexposed recovery schema.

Companies, applications, contacts, and references have `created_at`, `created_by`, `updated_at`, and `updated_by`, filled by database triggers. Creation fields are preserved on edit. Company edits remain creator-only; applications, contacts, and references remain private to their user.

Add roles manually in Supabase and assign `profiles.role_id`. The app cannot self-assign roles. Role labels do not change existing ownership permissions. Add company categories or application statuses directly in their lookup tables; the UI reads those rows.

Profile picture files remain in private Supabase Storage under the user's ID. `profiles.avatar_path` stores the file reference. Email remains synchronized from Supabase Auth. Pictures, account email, and phone are private.

Large imports still use bounded requests. Progress is kept in browser memory, and completed requests remain saved. There are no stored job or receipt records. A transaction timeout can be split safely; after an uncertain network failure, refresh before retrying because the request may already have committed.

Audit columns show creation and the latest edit; they do not constitute a complete historical event log. The old Updates editor and Updates export worksheet have been removed.

No builds, tests, or live migrations were run for the lookup/audit change, as requested.
