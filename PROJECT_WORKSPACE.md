# Project workspace

Project workspace has separate business tables and sidebar pages for projects, clients, and related records. Companies and Projects share the same role catalog and user assignments.

## Setup

1. Apply all pending Supabase migrations, including `202612180019_unified_roles.sql` after migrations 013–018. The unified-role migration retains all existing role assignments and migrates role references to the shared catalog.
2. Deploy the `workspace-users` Edge Function from `supabase/functions/workspace-users/index.ts`. Supabase provides `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` to hosted Edge Functions. The service key must never be added to a `VITE_*` variable or browser code.
3. Sign in using an existing account with the original Admin profile role. This account automatically has workspace administration access. In Users, assign workspace roles to existing users or register new users.
4. Enable the Phone provider in Supabase Authentication for hosted projects (with phone confirmations enabled). Administrators can register users with an email address, a mobile number including its country code, or both, along with a password. Confirm the contact details belong to the user before registering them. Users can sign in with their registered email address or mobile number.
5. Configure Preferences and Roles & permissions before inviting the team to use projects.

The function configuration disables the gateway's legacy JWT verification because the function verifies the bearer token itself through Supabase Auth. Missing/invalid authentication and missing user-management permissions are rejected before the service client is used.

Self-registration for the existing Companies module is retained. A self-registered account receives no project-workspace role automatically. Project users are registered by an administrator; the administrator supplies the password and communicates credentials securely. Passwords are neither stored in workspace tables nor returned by the registration function. Admins can also update user names/phone numbers, set passwords, and change multiple role assignments.

## Roles and permissions

`roles` is the role catalog. `role_permissions` contains the permission set and metadata for each catalog role. `work_user_roles` references `profiles.id` and `roles.id` and allows multiple roles per user. `profiles.role_id` records the primary assigned role, which is synchronized with the user's memberships. Authorization checks all memberships. Register User, Assign Roles and Roles & permissions use the same catalog.

The migration renames `work_roles` to `role_permissions`, maps existing workspace roles to shared role IDs by matching names, and copies existing profile roles into the membership table. Existing roles with matching names acquire the configured permissions of that shared role. Ambiguous duplicate names must be resolved before applying the migration.

- Admin has full workspace access and can also introduce projects as an employee.
- Employee initially accesses their introduced/assigned projects, leads, clients, related requests/invoices, and personal earnings.
- Client initially accesses their client-linked or introduced projects, project information, invoices, and introduction earnings; they can introduce projects and raise requests.
- Lead Generator, Developer, Manager and Accountant are initially designations without extra permissions. Assign Employee together with any desired designations. Admin can attach permissions to designations or create custom roles.
- Roles combine permissions by union. There are no deny rules. Removing a permission from one role does not remove access granted by another role.
- View/edit/delete permissions distinguish own or assigned records from all records. Create, project assignment, progress updates, commission payment management, user management, role management and preference management are separate permissions. Actions also require visibility of the affected record/project.
- System role names/types are retained. Admin roles always have full access; their permission checklist is not restrictive. System roles cannot be deleted, and a workspace admin cannot remove their own last Admin role.

Workspace business tables, role permissions and memberships have RLS enabled and no direct browser read/write privileges. Authenticated RPCs enforce permissions and data scope. People returned to ordinary users are limited to themselves and people connected to their visible projects. Admins/delegated user managers can see the user directory; project assigners can select staff. Company administration and project permissions use the same assigned roles, and existing company ownership rules remain in effect.

## Role dashboards

Apply `202612180016_role_dashboards.sql` for the separate dashboard read endpoints and role-based landing pages.

- **Admin Companies dashboard** reads company contributions and application activity across all users, including contributor details and read-only application/contact details. Company ownership and editing rules remain unchanged.
- **Admin Projects dashboard** reads all users' projects, progress, requests, clients, leads, invoices and introduction commissions. Financial totals are grouped by currency.
- **Employee dashboard** shows projects introduced as an employee, managed by the employee, or assigned to them for development. It reports active projects, average active progress, tickets and requirements.
- **Client dashboard** shows projects linked to the user's client account or introduced as a client, with amounts, progress, active tickets and requirements.

Employee/client dashboard relationships are enforced on the server in addition to configured permissions. A person with both roles has two dashboard entries, each with its own scope. Admin endpoints reject non-admin accounts. Accounts with no workspace role land on their profile rather than an admin overview.

Dashboard pages live in `src/pages/admin/dashboards`, `src/pages/employee/dashboards`, and `src/pages/client/dashboards`. Shared dashboard components and data loading live in `src/pages/shared/dashboards`; role-based menu and landing-page definitions live in `src/navigation/roleNavigation.js`. Operational project modules retain separate sidebar pages.

## Projects and earnings

Create a client first; an admin can link it to a registered Client account. Leads belong to their introducer and can be converted into projects. Employee-introduced projects automatically assign the introducing employee as lead manager. Client-introduced projects initially have no lead manager; an authorized assigner chooses an employee. A Client who also holds Employee can be assigned as lead manager. Developers must also hold Employee (designations may be added freely).

The introducing user, receiving client and lead manager are separate relationships. Introduction commission belongs to the introducing user even when a different manager is assigned later. Default rates are 15% for employee introductions and 10% for client introductions; a user with both roles chooses how to introduce a project.

Each project snapshots its commission rate, commission eligibility rule, currency, progress mode and default policy. Preference changes affect new agreements. Project amount edits recalculate unpaid commission using that project's original rate. Paid commissions cannot be edited, and financial history is retained rather than deleted.

Eligibility preferences:

- Admin approval: authorized earnings managers mark eligibility manually.
- Project completed: eligibility follows the project's Completed status.
- Full project amount received: total recorded invoice receipts must cover the project amount.

Actual commission payment is always explicitly recorded with a date and payment reference; this does not transfer money. Cancelled projects cannot pay commissions. Project amounts/currencies cannot be changed after commission payment. Pending/payable/paid earnings are visible to the beneficiary; admins or users with all-earnings permission can view everyone.

Progress can be a manually maintained percentage or the percentage of completed milestones. Completing milestones recalculates percentage; project status is managed explicitly. Policy text is shown with the project and can be tailored by users with project-edit permission.

Invoices have unique automatically assigned numbers, issue/due dates, amounts and recorded receipts. Preferences configure currency, numbering prefix, default payment term and whether partial payments are allowed. They are invoice records, not a payment gateway or accounting integration. Tickets and requirements each support project association, description, status and response.

## Scope of delivery

These are source-code changes. Applying the migration and deploying the Edge Function are required before using the module in a hosted application. No deployment, builds, compilation, or tests were run as part of this implementation.
