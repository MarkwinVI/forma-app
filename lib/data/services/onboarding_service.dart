import '../models/onboarding_profile_model.dart';
import 'analytics_service.dart';
import 'supabase_service.dart';

/// Reads and writes the post-signup onboarding answers
/// (`user_onboarding_profiles`, one row per user).
class OnboardingService {
  final _client = SupabaseService.client;

  /// Memoized per user so the warm-up in main() and the onboarding gate
  /// share one lookup. A cached `false` stays correct until [saveProfile]
  /// flips it, and account deletion issues a new user id, so entries never
  /// go stale.
  static final _completedCache = <String, Future<bool>>{};

  /// Whether this user has finished the onboarding flow. New accounts —
  /// including re-registrations after an account deletion — have no row
  /// and are routed through onboarding.
  Future<bool> hasCompletedOnboarding(String userId) {
    return _completedCache[userId] ??= () {
      final future = _fetchCompletedOnboarding(userId);
      // A failed lookup must not stick, or the gate's Retry would replay
      // the same error for the rest of the session.
      future.then<void>((_) {}, onError: (Object _) {
        if (identical(_completedCache[userId], future)) {
          _completedCache.remove(userId);
        }
      });
      return future;
    }();
  }

  /// Drops the memoized answer for [userId], after a row was deleted behind
  /// this service's back (the developer reset). The next lookup asks again.
  static void forgetCompleted(String userId) {
    _completedCache.remove(userId);
  }

  Future<bool> _fetchCompletedOnboarding(String userId) async {
    final row = await _client
        .from('user_onboarding_profiles')
        .select('user_id')
        .eq('user_id', userId)
        .maybeSingle();
    return row != null;
  }

  /// The archetype the user picked, or null before onboarding.
  Future<String?> fetchArchetype(String userId) async {
    final row = await _client
        .from('user_onboarding_profiles')
        .select('archetype')
        .eq('user_id', userId)
        .maybeSingle();
    return row?['archetype'] as String?;
  }

  /// The gender answered in onboarding: 'f', 'm', or null for "Rather not
  /// say" and before onboarding.
  Future<String?> fetchGender(String userId) async {
    final row = await _client
        .from('user_onboarding_profiles')
        .select('gender')
        .eq('user_id', userId)
        .maybeSingle();
    return row?['gender'] as String?;
  }

  Future<void> saveProfile(OnboardingProfileModel profile) async {
    await _client
        .from('user_onboarding_profiles')
        .upsert(profile.toMap(), onConflict: 'user_id');
    _completedCache[profile.userId] = Future.value(true);

    AnalyticsService.capture(
      'onboarding_finished',
      properties: {
        'archetype': profile.archetype,
        'radar_balanced': profile.radarBalanced,
        if (profile.radarAngleDeg != null)
          'radar_angle_deg': profile.radarAngleDeg!,
        'age': profile.age,
        if (profile.gender != null) 'gender': profile.gender!,
        if (profile.trainingFrequency != null)
          'training_frequency': profile.trainingFrequency!,
        // The options only: the words behind "Other" stay in the database.
        if (profile.motivations.isNotEmpty) 'motivations': profile.motivations,
        if (profile.motivations.isNotEmpty)
          'has_motivation_note': profile.motivationOther != null,
      },
      // The durable traits, kept on the person so any event can be
      // segmented by them.
      personProperties: {
        'archetype': profile.archetype,
        'age': profile.age,
        if (profile.gender != null) 'gender': profile.gender!,
        if (profile.trainingFrequency != null)
          'training_frequency': profile.trainingFrequency!,
        if (profile.motivations.isNotEmpty) 'motivations': profile.motivations,
      },
    );
  }
}
