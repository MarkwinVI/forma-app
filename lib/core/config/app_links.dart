import 'package:flutter/foundation.dart';

/// Public pages the app links out to.
class AppLinks {
  AppLinks._();

  static final Uri terms = Uri.parse('https://tryforma.co/terms');
  static final Uri privacy = Uri.parse('https://tryforma.co/privacy');

  /// The store's subscription management page — where plan changes and
  /// cancellation happen. Apple's on its platforms; on Android Google
  /// Play's, opened on [subscriptionId] when the plan is known and on the
  /// account's list of subscriptions otherwise.
  static Uri manageSubscriptions({String? subscriptionId}) {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return Uri.parse('https://apps.apple.com/account/subscriptions');
    }
    return Uri.https(
      'play.google.com',
      '/store/account/subscriptions',
      subscriptionId == null
          ? null
          : {'sku': subscriptionId, 'package': androidPackage},
    );
  }

  /// The app's id on Google Play.
  static const String androidPackage = 'co.tryforma.app';
}
