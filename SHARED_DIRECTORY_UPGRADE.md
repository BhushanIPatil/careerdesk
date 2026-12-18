> Historical guide: this documents an earlier migration stage. Use [NORMALIZED_SCHEMA.md](NORMALIZED_SCHEMA.md) for the current multi-user tables, private profiles/images, and batched merge-import behavior.

# Shared Companies and Users: Upgrade Guide

CareerDesk now has a shared company directory and individual user accounts. Company details contributed by one member can be seen by every signed-in member. The interface uses modules such as Companies, Applications, Contacts, Users, and Data & backups.

## What is shared?

| Information | Who can see it? | Who can edit it? |
| --- | --- | --- |
| Company name, website, careers links, public application email, location, industry, and recognized company/source fields | All signed-in members | The member who contributed that company |
| Application status, priority, target role, dates, follow-up action, notes, personal contacts, and additional spreadsheet columns | The user who saved them | That user |
| Member display names and company contribution counts | All signed-in members | Each member can change their own display name |
| Account email | Its account owner in the header menu | Account email editing is not provided in this interface |

Existing active company contributions become visible to signed-in members after the upgrade. Existing application notes, contacts, statuses, and unknown spreadsheet columns remain private. Retired or unfinished upload copies remain hidden. Visitors must still sign in to use the directory.

Companies contributed by different users can have the same original record ID without colliding. Existing duplicate companies are preserved. When an import matches another member's company, it can save your personal tracking for that company; it does not overwrite the contributor's public details.

## User account menu

Click the user icon in the header to see your name and email. The menu provides:

- **My profile:** opens the Users module, where you can change your display name.
- **Reset password:** emails a password-reset link to your account address.
- **Logout:** signs out on the current device.

New accounts enter a full name during registration. Existing members can set their name in Users. Member listings never include authentication email addresses.

## Backups, imports, and deletion

Large uploads still use small, retryable batches and publish only after all batches complete. A user's upload contains their own company contributions and personal tracking references; it never copies or replaces another user's company data.

A full JSON backup contains your contributions and your saved personal tracking. Restoring it replaces those records for your account. Other members' contributions remain in the shared directory. Excel/PDF directory exports include shared company fields plus only your own personal details.

Only a contributor can delete their shared company. Deletion removes the company from the directory for every member. Back up your data before removing or replacing contributions. Personal tracking references belonging to other users are not deleted by that operation, but the company is no longer displayed unless its contributor restores it.

## Apply the database update

Apply migrations in filename order. The new file is:

[`supabase/migrations/202612180003_shared_directory_users.sql`](supabase/migrations/202612180003_shared_directory_users.sql)

From the VS Code terminal in the linked CareerDesk folder:

```powershell
npx supabase db push --remote
```

Review the pending migration list before confirming. If both earlier migrations are already tracked as applied, only this new migration should be pending. You can also run the new SQL once in the Supabase SQL Editor, but keep the CLI migration history consistent if you mix workflows. Do not rerun the original migration or reset an existing database.

Then push the updated code and redeploy through your Vercel workflow. Refresh the website after deployment. No environment variables or secret keys need to be added.

The migration adds `profiles` for member names and `directory_state` for shared update notifications. There are now **five application tables**:

| Table | Purpose |
| --- | --- |
| `companies` | Company contributions and private personal tracking records |
| `workspaces` | Internal per-user dataset pointers and save revision checks; there is no workspace selection feature in the interface |
| `company_uploads` | Safe upload sessions and retry receipts |
| `profiles` | Member display names, without authentication emails |
| `directory_state` | A shared revision used to refresh directory and user information |

Supabase's built-in `auth.users` table continues to manage login accounts. Internal tables keep owner-only access rules. A bounded authenticated API returns recognized company fields alongside the requesting user's personal data. The internal helper schema is not granted to browser roles.

## Verify after deploying

1. Sign in as two different users in separate browsers or browser profiles.
2. Add a company as the first user. Confirm that the second user sees it and its contributor's name.
3. Save a note, contact, and application status as each user. Confirm that each sees only their own personal information.
4. Check that the second user cannot edit the first user's company details or delete the contribution.
5. Open Users, change your display name, and check the profile menu and contributor name.
6. Use Reset password and verify that the email link reaches the configured password-reset page.

Automated tests cover these data-access rules with the actual SQL migrations, plus browser checks for the header menu, profile editing, shared records, and the phone layout. Hosted email delivery and your deployed Supabase configuration still need the checks above.
