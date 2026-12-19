import 'package:flutter_test/flutter_test.dart';
import 'package:forma_app/data/services/dev_access.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

User _user({required String? email, required String provider}) {
  return User(
    id: 'user-1',
    appMetadata: {'provider': provider},
    userMetadata: const {},
    aud: 'authenticated',
    email: email,
    createdAt: '2026-12-20T00:00:00Z',
  );
}

void main() {
  test('the two password test accounts get the developer tools', () {
    for (final email in ['markuss@tryforma.co', 'eriks@tryforma.co']) {
      expect(
        DevAccess.isTestAccount(_user(email: email, provider: 'email')),
        isTrue,
      );
    }
    expect(
      DevAccess.isTestAccount(
        _user(email: 'Markuss@TryForma.co', provider: 'email'),
      ),
      isTrue,
    );
  });

  test('nobody else does', () {
    expect(DevAccess.isTestAccount(null), isFalse);
    expect(
      DevAccess.isTestAccount(
        _user(email: 'hello@tryforma.co', provider: 'email'),
      ),
      isFalse,
    );
    expect(
      DevAccess.isTestAccount(_user(email: null, provider: 'email')),
      isFalse,
    );
    // The same address on an Apple or Google sign-in is a real account.
    for (final provider in ['apple', 'google']) {
      expect(
        DevAccess.isTestAccount(
          _user(email: 'markuss@tryforma.co', provider: provider),
        ),
        isFalse,
      );
    }
  });
}
