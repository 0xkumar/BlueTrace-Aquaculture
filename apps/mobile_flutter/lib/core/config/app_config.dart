abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );
  static const environment = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'development',
  );

  /// The native callback identity used after Supabase email or OAuth login.
  ///
  /// Keep this in sync with the Android intent filter and iOS URL scheme.
  static const authCallbackScheme = 'com.aqualedger.aqualedgermobile';
  static const authCallbackHost = 'login-callback';

  /// Return address used after a Supabase email magic link or Google OAuth.
  ///
  /// This is deliberately an app-owned URL scheme, rather than a web URL, so
  /// Android and iOS can bring the user back to the same installed app.
  static const authRedirectUrl = String.fromEnvironment(
    'AUTH_REDIRECT_URL',
    // URI schemes cannot contain underscores. This is intentionally distinct
    // from the Android application ID, which does contain one.
    defaultValue: '$authCallbackScheme://$authCallbackHost/',
  );
  static bool get hasSupabase =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;
  static bool get demoMode => !hasSupabase;
}
