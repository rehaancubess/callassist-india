import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/state/app_state.dart';
import 'package:callcentral/state/session_store.dart';
import 'package:callcentral/services/account_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('retention survives closing the app', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await SessionStore.open();
    await store.saveRetention(TranscriptRetention.oneDay);
    final state = AppState();
    await state.restore(store);
    expect(state.retention, TranscriptRetention.oneDay);
    state.dispose();
  });
  test('account clearing removes personal name and retention', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await SessionStore.open();
    final state = AppState();
    await state.restore(store);
    state.setDisplayName('Priya');
    state.signIn('123');
    state.retention = TranscriptRetention.forever;
    state.signOut();
    await state.clearAccountStorage();
    expect(state.displayName, isEmpty);
    expect(store.name, isNull);
    expect(store.retention, TranscriptRetention.sevenDays);
    state.dispose();
  });
  test(
    'unconfigured privacy API fails without changing the preference',
    () async {
      final state = AppState();
      final account = AccountService();
      await expectLater(
        account.setRetention(state, TranscriptRetention.forever),
        throwsA(isA<AccountFailure>()),
      );
      expect(state.retention, TranscriptRetention.sevenDays);
      account.dispose();
      state.dispose();
    },
  );
}
