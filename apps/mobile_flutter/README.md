# AquaLedger Mobile

Flutter client for farmer/owner, manager, buyer, and hatchery workflows. Android is the primary target; iOS and web runners are included for development and QA.

## Run in demo mode

```bash
flutter pub get
flutter run
```

Use OTP `123456`. Demo mode is selected automatically when Supabase compile-time values are absent.

Pond creation now includes satellite boundary mapping. Open **Create pond → Mark Pond on Map**, draw at least three corners, confirm the area, then save. GPS is optional. See [mapping setup and backend migration](../../docs/POND_BOUNDARY_MAPPING.md). Demo ponds are saved locally so their boundaries can be reopened after restarting.

## Run against Supabase

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

The mobile app and Admin Console must use the same Supabase project. A plain
`flutter run` starts the local demo repository; its sample pond-application
catalog is intentionally isolated from applications created in Admin. Rebuild
or restart the mobile app with the two values above after changing projects.

Never ship a service-role key in the app. Before release, complete the platform-specific signing, deep-link, FCM/APNs, privacy, and store configuration documented in the monorepo production-readiness guide.

## Free test sign-in: email and Google

The production-configured app offers three sign-in methods: email magic link,
Google, and mobile OTP. For a no-cost pilot, enable **Email** and optionally
**Google** in **Authentication → Providers** in Supabase. Mobile OTP needs an
SMS provider and can remain disabled.

In **Authentication → URL Configuration**, set the **Site URL** and add this
same value as a **Redirect URL** for a native-only pilot. The Site URL is the
fallback when a link cannot use an allowed redirect URL:

```text
com.aqualedger.aqualedgermobile://login-callback/
```

For Google, create a **Web application** OAuth client in Google Cloud. Copy the
Supabase callback URL displayed under **Authentication → Providers → Google**
into that client's authorized redirect URIs, then paste the Google client ID
and client secret into the same Supabase Google provider form. The client secret
belongs only in Supabase, never in this repository or the mobile APK.

Build a staging APK with the project URL and publishable key:

```bash
flutter build apk --release --split-per-abi \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

## Verify

```bash
flutter analyze
flutter test
flutter build apk --debug
```
