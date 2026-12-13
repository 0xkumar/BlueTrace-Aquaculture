# Email code sign-in

BlueTrace can show a code entry screen while keeping existing email links. Both emails include `{{ .Token }}` and `{{ .ConfirmationURL }}`: the code is entered in the app, and the link remains available for older installed versions. The request and code-verification endpoints are Supabase Auth, with normal signup and session handling. [Supabase passwordless email](https://supabase.com/docs/guides/auth/auth-email-passwordless), [template variables](https://supabase.com/docs/guides/auth/auth-email-templates).

To use the same account on another phone, enter the same email address in BlueTrace on that phone, request a code, then enter the code there. The inbox can be open on another device. Complete existing new-account setup only when that email is new. This change does not merge separate email or phone-number accounts. The app signs out only the current phone; the hosted session policy must also allow multiple devices.

## Hosted project setup

1. Open the existing project's **Authentication → Email Templates**. Copy the current templates somewhere private before editing.
2. For **Magic Link**, use subject `Your BlueTrace sign-in code` and the complete contents of [magic_link.html](../supabase/templates/magic_link.html).
3. For **Confirm signup**, use subject `Confirm your BlueTrace email` and [confirmation.html](../supabase/templates/confirmation.html). Covering both templates keeps the code visible for new and existing email users. Supabase defines these as separate templates. [Template setup](https://supabase.com/docs/guides/local-development/customizing-email-templates).
4. Under **Authentication → URL Configuration**, add `com.aqualedger.aqualedgermobile://login-callback/` to the redirect allow list. Keep existing redirects and Site URL used by Google, web and older apps.
5. Under **Authentication → Sessions**, ensure **Single session per user** is **off**, so signing into the second phone does not terminate the first phone’s session. Other session expiry settings can remain as configured.
6. Keep the current email provider, SMTP sender, signup policy and Google/SMS configuration. No SQL migration is required.

Local `supabase/config.toml` points to both HTML files and includes the current native callback. Local template configuration does not update the hosted project. [Local templates and configuration](https://supabase.com/docs/guides/local-development/customizing-email-templates).

## Management API option

With an existing authorized personal access token in `SUPABASE_ACCESS_TOKEN` and the project reference in `SUPABASE_PROJECT_REF`, run:

```bash
node scripts/configure-email-otp.mjs
```

This reads configuration and reports changed field names and content fingerprints. Review the HTML templates, then explicitly apply:

```bash
node scripts/configure-email-otp.mjs --apply
```

The helper reads again before writing, aborts on concurrent changes to the managed fields, submits only the four subject/template fields plus a missing native redirect, and verifies the result. It preserves SMTP credentials and sender details without printing them, and makes no email requests. The token needs the appropriate Auth configuration read/write permissions. [Management API](https://supabase.com/docs/reference/api/v1-update-auth-service-config).

## Expiry and delivery

This setup leaves the existing email OTP expiry and code length unchanged. The code entry must accept the project's configured length; Supabase supports 6–10 email OTP digits. [CLI email settings](https://supabase.com/docs/guides/local-development/cli/config#auth.email.otp_length).

Changing **Email OTP expiration** also changes the validity of email links, including signup and recovery links. If a shorter lifetime such as 600 seconds is wanted, review that shared effect before changing it. [Passwordless email expiry](https://supabase.com/docs/guides/auth/auth-email-passwordless#with-otp).

These repository changes do not confirm production deployment or email delivery. Once the hosted templates are applied, use an authorized test account to check existing-user and first-signup code flows, the retained email link, Google and SMS sign-in, and signing into the same email on a second phone. Preserve existing SMTP delivery configuration; Supabase's built-in sender has recipient restrictions. [SMTP delivery](https://supabase.com/docs/guides/auth/auth-smtp).
