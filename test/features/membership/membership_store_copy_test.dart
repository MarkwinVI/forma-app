import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/core/config/app_links.dart';
import 'package:forma_app/features/membership/membership_copy.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('on Android the store is the Play Store and managing opens Google Play',
      () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(MembershipStoreCopy.store, 'Play Store');
    expect(MembershipStoreCopy.account, 'Google account');

    final known =
        AppLinks.manageSubscriptions(subscriptionId: 'forma_pro_monthly');
    expect(known.host, 'play.google.com');
    expect(known.path, '/store/account/subscriptions');
    expect(known.queryParameters, {
      'sku': 'forma_pro_monthly',
      'package': 'co.tryforma.app',
    });

    expect(
      AppLinks.manageSubscriptions().toString(),
      'https://play.google.com/store/account/subscriptions',
    );
  });

  test('on iOS the store is the App Store and managing opens Apple', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(MembershipStoreCopy.store, 'App Store');
    expect(MembershipStoreCopy.account, 'Apple ID');
    expect(
      AppLinks.manageSubscriptions(subscriptionId: 'forma_pro_monthly')
          .toString(),
      'https://apps.apple.com/account/subscriptions',
    );
  });
}
