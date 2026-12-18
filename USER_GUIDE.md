Current schema and lookup/audit changes: [SCHEMA_CHANGES.md](SCHEMA_CHANGES.md).

# CareerDesk: User Guide

CareerDesk helps you discover companies and manage your own job search. Company details are shared with signed-in users. Your applications, notes, contacts, references, and audit information stay private to your account.

Use the same account on different devices to continue your own progress. You need an internet connection to load and save records; the app does not queue offline edits.

## Main modules

| Module | What it does |
| --- | --- |
| Overview | Shows the shared company count, your application/interview counts, your connections, due follow-ups, and company locations. |
| Companies | Browses shared companies, lets you add contributions, and opens company details plus your private records. |
| Applications | Groups your applications by status. You can track more than one role at the same company. |
| Contacts | Shows the company contacts you saved. |
| References | Shows the private referrals/references you saved. |
| Users | Manages your own name, email display, phone, picture, and contribution summary. |
| Data & backups | Imports spreadsheets, exports reports, downloads job-search backups, and merges backups back into your account. |

## 1. Sign in and manage your account

Create an account with your full name, email, and password. Confirm your email when prompted, then sign in. Use Forgot password? if you need a reset link. Email delivery depends on the project's Supabase authentication/email configuration.

Click the user icon in the header to see your name, email, phone, and profile picture. The menu provides My profile, Reset password, and Logout. Logout signs you out on the current device; other devices remain signed in.

In Users you can:

1. Edit your display name.
2. Enter or change your phone number.
3. Choose a JPEG, PNG, or WebP profile picture of up to 5 MB.
4. Click Save profile.

Your email is shown read-only and is synchronized from your Supabase login account. Your email, phone, and profile picture are private. Your display name identifies company contributions you create. You cannot browse other people's full account profiles.

Use Remove picture and then Save profile to clear the current image. Pictures live in private Supabase Storage, and their paths are stored with your profile. The header loads a temporary authorized image link.

## 2. Understand what is shared

If Alice adds a company, Bob can discover its company details and careers link. Alice manages that contribution's public details. Bob can add his own applications, recruiter contacts, referrals, and notes without sharing them with Alice.

A company's creator cannot see or change another user's private records. Your private records are linked to a shared company rather than placed inside its public data.

Recognized company/source fields are shared; unknown spreadsheet columns remain in private application extra fields. Confirm that information belongs in company details before adding it there.

## 3. Import Excel or CSV

1. Click Import Excel, or open Data & backups → Import spreadsheet.
2. Choose an `.xlsx`, `.xls`, or `.csv` file.
3. Choose the company worksheet and review the preview.
4. Click Import companies and keep the tab open while it runs.

Use a company-name column such as Company or Company name. Common fields such as Website, City, Country, Email, Notes, and Application status are recognized. Rows without a company name are skipped. Unknown named columns are preserved privately.

Matching companies enrich missing information while preserving existing edits. If another user created a company, an import cannot overwrite that user's public details. It can save your own application and connection information for it.

The bundled 17,874-company directory is available through Load company list on an empty dashboard. Source data does not guarantee that a company is hiring now; verify opportunities through its own careers website.

Files can be up to 40 MB and 100,000 rows per import. Each request is smaller, and timed-out batches are reduced automatically. The progress display shows confirmed records.

**Completed batches stay saved.** If you cancel or a later batch fails, refresh the directory and retry the file. The app merges matching records in small requests. After an uncertain network error, refresh before retrying. It does not roll back earlier successful batches or replace the entire shared directory.

Workbooks exported by the current app also contain Contacts and Applications sheets. These restore the corresponding private records. References are marked by Type in Contacts. Company and child-record IDs help keep links consistent during reimport.

## 4. Add or edit a company

Click Add company to create a contribution, or open an existing company from Companies.

Company fields include name, website, careers/application links, public company email, LinkedIn URL, location, industry, and recognized source details. Only the creator can edit those public fields; other members see them read-only.

The company editor also contains your own application fields, Contacts and Source data. Your application progress and personal connections are private even when the company belongs to another contributor.

Click Save company to persist editor changes. Cancel discards unsaved changes. A field change or Keep contact/Keep update alone is not a final database save.

## 5. Track multiple applications

The Details tab has an Application record selector. Choose a saved application to edit it, or click New application to track another role at the same company.

For each application you can keep:

- Target role, status, and priority.
- Applied date and follow-up date.
- Next follow-up action and personal notes.
- Additional private fields imported from a spreadsheet.

Statuses are Not applied, Shortlisted, Applied, In progress, Interview, Offer, Rejected, and Withdrawn. Choosing Applied fills an empty applied date; you can change it.

Your Applications board groups actual application records, so two roles at one company can appear as two cards. Open a card to edit that application. Use Show more where a large status group has more cards.

Delete application removes only the selected application from your account. It keeps company details, contacts, references, and history. Review the confirmation before proceeding.

## 6. Keep private contacts and references

1. Open a company and select Contacts.
2. Choose Add contact or Add reference.
3. Fill the name and any role/relationship, email, phone, LinkedIn link, or notes.
4. Click Keep contact.
5. Click Save company.

References are saved separately from contacts in the database. The company editor groups the connection forms together for convenience; the main Contacts and References modules list them separately.

Company categories can be selected by the creator in the editor and filtered in Companies. Category and application-status choices come from their Supabase lookup tables. Your role is shown read-only in Users and assigned manually in Supabase.

You can edit or remove your own entries. Removing someone in the editor is saved when you click Save company. A company's imported public application email is separate from your private people records.

## 7. Add private application notes

Open a company and choose Updates. Enter a Private update, click Keep update, then Save company. The note appears in your private activity history.

Application status changes and connection changes also generate private activity entries. These updates are visible only to you, including when another person contributed the company.

## 8. Search and follow up

Companies supports search across company names, locations, technologies, and your own notes, roles, and contacts. Filter by country or application status, use Added by me, or sort alphabetically, by recent company updates, or by follow-up date. The directory displays 50 companies per page.

Set a follow-up date and action on an application to see it in Overview → Next on your list. These are in-app reminders. CareerDesk does not send scheduled reminder emails or phone notifications.

Contacts and References have their own search fields. Select individual companies or the current directory page to create a smaller export.

## 9. Export and back up

| Format | Best use | Contents |
| --- | --- | --- |
| Excel | Spreadsheet work and structured sharing | Companies, Contacts (including references), and Applications worksheets. |
| PDF | Reading, printing, or sharing a report | Company and selected/current application summaries, follow-ups, links, personal contacts, and notes. |
| JSON backup | The most complete job-search restore | Your contributions, all saved applications, contacts, references, and private extra fields. |

Filter/select Companies and click Export for a smaller report. Data & backups → Export directory exports the current directory selection after clearing filters. Personal details in exports are yours, never another user's.

Use Download full backup to save your own job-search records. JSON backups do not contain profile-picture image files, login passwords, or authentication email settings. Keep copies somewhere private; they may contain phone numbers, email addresses, and personal notes.

## 10. Restore a backup

1. Sign in to the destination account.
2. Open Data & backups → Restore backup.
3. Select your CareerDesk JSON backup.
4. Review the merge message and confirm.

Restore merges backup records into your account. It does not empty the directory or delete current records omitted from the backup. Only company contributions you own can have their public details updated. Other users' private records are never changed.

Original version-1 backups remain supported. Current version-2 backups preserve multiple applications and private updates. Files can be up to 100 MB, with the same bounded upload behavior and service limits. Confirmed batches remain saved if a restore is interrupted.

## 11. Synchronization and conflicting edits

Saved company changes refresh other users' directory views. Your private changes refresh your own signed-in devices. Visible tabs also check periodically and when you return to the tab or reconnect. Use Refresh to check immediately.

If a record changed while you were editing, the app rejects an older save and keeps the draft open. Copy any unsaved text you need, close the editor, refresh, reopen the current record, and reapply your changes. This prevents an old application or contact list from silently replacing newer data.

## 12. Archive a company

Only a company's creator can use Delete in its editor. The confirmation explains that this archives the shared company rather than deleting everyone's private progress.

Archived companies disappear from the active company directory. Your existing applications, contacts, references, and updates remain saved and accessible through your private history. A creator can explicitly Restore company. Saving a private application on an archived company does not automatically publish it again.

## 13. A simple daily routine

1. Review follow-ups in Overview.
2. Find companies and open their careers links.
3. Apply on the relevant external website yourself.
4. Record each role and application status in CareerDesk.
5. Add contacts/referrals and private application notes.
6. Save, set the next action, and keep periodic JSON backups.

CareerDesk organizes records you enter or import. It does not apply for jobs, scrape private contacts, read your inbox, verify spreadsheet accuracy, or automatically update statuses from job portals.

For setup, see [README.md](README.md). For technologies/secrets, see [TECHNOLOGY_STACK.md](TECHNOLOGY_STACK.md). For tables, permissions, migration, and Storage details, see [NORMALIZED_SCHEMA.md](NORMALIZED_SCHEMA.md).
