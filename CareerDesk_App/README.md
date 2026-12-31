# CareerDesk Mobile — Flutter

This is the native Flutter frontend for the same CareerDesk Supabase backend. It uses Material 3, CareerDesk green (`#1B5E42`), Roboto typography, the existing logo, mobile cards, bottom navigation and touch-sized controls. Android and iOS projects are included with the same provisional app ID `com.careerdesk.app`.

## Run on your connected Android phone

From the repository root:

```powershell
cd CareerDesk_App
flutter run -d PVZXAQ5TPZJVMJKJ --dart-define-from-file=../.env
```

The Flutter SDK, installed Android SDK and existing Flutter/Gradle configuration are used. Dependencies were already resolved and the lockfile generated from the local pub cache. If another machine needs them, run `flutter pub get` first. The parent `.env` contains the existing public Supabase URL and publishable key. Supply only these public settings in a Dart define file. Service-role and notification-provider secrets belong on the backend.

On macOS use `flutter run -d <ios-device-id> --dart-define-from-file=../.env` after configuring Xcode signing. The iOS deployment target is 15.0. Do not reuse debug signing credentials for a store release.

## Modules

- Existing Supabase email/mobile sign-in, secure on-device session storage, logout, profile pictures, account editing and password recovery.
- Admin company and project dashboards, Employee dashboard, and Client dashboard.
- Private company directory, category and status filters, search, pagination, add/edit/archive/restore, multiple tracked applications with status/date/follow-up and methods, and contacts/references.
- Workspace project, client, lead, milestone, ticket, requirement, invoice and commission management.
- User registration, credential management and role assignment; role permissions and workspace preference settings.
- XLSX, legacy XLS and CSV import with column mapping and preview, existing starter workbook, merge batches, JSON backup/restore and PDF/Excel export with selected or filtered company records.

All workspace mutations call the existing `work_save`, `work_delete` and `workspace-users` function. Access is loaded from `work_access`, and individual actions use the backend's `can_edit`, `can_delete`, `can_progress`, roles and permissions. The same RLS and ownership protections apply. The app refuses to expose modules when role context cannot be loaded. The legacy XLS parser runs the existing SheetJS library locally without a web interface; the application screens are Flutter.

## Notification setup

The app uses Firebase Messaging and opts each installation into the existing `mobile_notification_devices` table. The mobile push dispatcher already exists in `../supabase/functions/mobile-push`. Before using live notification delivery:

1. Apply the existing mobile device registration migration `202612180021_mobile_notification_devices.sql` and deploy the `mobile-push` function.
2. Create the Firebase Android app for `com.careerdesk.app` and place `google-services.json` in `android/app/`. The Gradle configuration applies Google's plugin when that file exists.
3. On iOS, add `GoogleService-Info.plist` to the Runner target and configure Push Notifications / Keychain Sharing capabilities and APNs signing in Xcode. Use the matching Firebase app ID and bundle ID.
4. Configure Firebase service account and APNs key secrets on the server, and wire trusted business-event jobs to dispatch notifications to the appropriate recipient. Never bundle server credentials in the app.

When Firebase is unconfigured, the notification setting explains the missing configuration without preventing normal sign-in or other functionality. The app registers Android FCM tokens and iOS APNs tokens with the same authenticated backend.

For recovery links, allow `careerdesk://auth/reset-password` in Supabase Auth. Both native platforms register that scheme. Verify production app links and credentials before release.

## Source layout

- `lib/main.dart` — authentication, permission-aware shell and bottom navigation.
- `lib/api.dart` — Supabase RPCs, versioned records, profile storage and secure sessions.
- `lib/widgets.dart` — shared native form controls and CareerDesk visual styling.
- `lib/companies.dart` — directory, applications and people.
- `lib/workspace.dart` — workspace modules, financial actions, roles and preferences.
- `lib/dashboard.dart` — role dashboards.
- `lib/data_transfer.dart`, `lib/legacy_workbook.dart` — import/export and backup flows.
- `lib/profile.dart`, `lib/push.dart` — profile and device notification registration.

The previous Capacitor project is preserved locally in the ignored `.capacitor-legacy/` folder for rollback. Flutter is the active mobile project. The original React website and Supabase business schema remain the shared authoritative implementation.

No build, compilation, launch or test commands were used during this rewrite. Native device behavior, live backend parity, push delivery, release signing and app store submission still require verification.
