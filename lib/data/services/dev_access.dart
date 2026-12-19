import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_service.dart';

/// Who gets the developer tools: every account in a debug build, and in a
/// shipped build only the test accounts below.
class DevAccess {
  /// The team's test accounts. Made by hand in the Supabase dashboard and
  /// signed in to with email and password, through the sheet behind ten
  /// taps on the sign-in page's mark.
  static const testAccountEmails = {
    'markuss@tryforma.co',
    'eriks@tryforma.co',
  };

  /// Whether the developer tools are on for whoever is signed in now.
  static bool get enabled =>
      kDebugMode || isTestAccount(SupabaseService.client.auth.currentUser);

  /// A test account is one of [testAccountEmails] that signs in with a
  /// password. An Apple or Google account that happens to carry the same
  /// address is somebody's real account and does not count.
  @visibleForTesting
  static bool isTestAccount(User? user) {
    if (user == null) return false;
    if (user.appMetadata['provider'] != 'email') return false;
    return testAccountEmails.contains(user.email?.trim().toLowerCase());
  }
}
