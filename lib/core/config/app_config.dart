import 'package:flutter/foundation.dart';

/// Replace these placeholder values with your actual Supabase project credentials.
/// Find them at: https://supabase.com/dashboard → your project → Settings → API
class AppConfig {
  static const String supabaseUrl = 'https://pcardimuewjcegourlgo.supabase.co';
  static const String supabaseAnonKey =
      'sb_publishable_5AHTjZh-G8mwtJyvHwo7Bg_1v3KFmP4';

  /// PostHog project (EU Cloud): https://eu.posthog.com → Settings → Project
  static const String posthogApiKey =
      'phc_wwrCxQh98KgQmdBYFGRtdASPEXe2BZni9Coimmw86Z53';
  static const String posthogHost = 'https://eu.i.posthog.com';

  /// Google Cloud → APIs & Services → Credentials → the OAuth client of type
  /// "Web application" — the same Client ID entered under Supabase →
  /// Authentication → Providers → Google. Google signs the ID token for this
  /// client; Android identifies the app itself by package name + SHA-1, so
  /// no Android client ID is needed here.
  static const String googleWebClientId =
      '892742802208-lplmfinelmg29vr1ov181hlsfilri0mb.apps.googleusercontent.com';

  /// RevenueCat → Project → Apps → the iOS app's public API key. Safe to
  /// ship: it only identifies the app, like the Supabase anon key.
  static const String revenueCatAppStoreApiKey =
      'appl_YTOjGLODthvJuPDdkxSqXLNqBpD';

  /// The same, for the Play Store app in the RevenueCat project. A key only
  /// reaches its own store's products, so Android cannot borrow the iOS one.
  static const String revenueCatPlayStoreApiKey =
      'goog_GvVuecvmIZVuwxuNfcXgRxvHYOj';

  /// RevenueCat's Test Store key: debug builds buy from a simulated store,
  /// so the whole trial flow runs on a simulator with no sandbox account.
  static const String revenueCatTestStoreApiKey =
      'test_zIHzhmYIczwnJggkNbZkkPBnkeQ';

  /// Sentry → forma-rf → Settings → Projects → the app's project → Client
  /// Keys (DSN). Public like the keys above: it only says where error
  /// reports go. Empty keeps the SDK off.
  static const String sentryDsn =
      'https://7a23ad3f4cb431b1fa23bf5a8f50423d@o4512392654946304.ingest.de.sentry.io/4512392695578704';

  /// The key the build talks to RevenueCat with — the Test Store in debug
  /// builds, otherwise the store the platform buys from.
  static String get revenueCatApiKey => kDebugMode
      ? revenueCatTestStoreApiKey
      : sellsOnPlay
          ? revenueCatPlayStoreApiKey
          : revenueCatAppStoreApiKey;

  /// Whether this build sells through Google Play rather than the App
  /// Store or the Test Store.
  static bool get sellsOnPlay =>
      !kDebugMode && defaultTargetPlatform == TargetPlatform.android;
}
