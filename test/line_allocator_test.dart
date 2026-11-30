import 'package:flutter_test/flutter_test.dart';
import 'package:callcentral/models/models.dart';
import 'package:callcentral/services/account_service.dart';
import 'package:callcentral/services/line_allocator.dart';

class FakeAccount extends AccountService {
  Map<String, dynamic> result = {
    'extension': '7001',
    'publicNumber': '+918043513852',
    'mode': 'access',
    'incomingEnabled': false,
  };
  Object? failure;
  Map<String, dynamic>? sent;
  @override
  Future<Map<String, dynamic>> request(
    String method,
    String path, [
    Map<String, dynamic>? data,
  ]) async {
    expect(method, 'POST');
    expect(path, '/v1/line');
    sent = data;
    if (failure != null) throw failure!;
    return result;
  }
}

void main() {
  test(
    'access uses a shared public number with a separate private endpoint',
    () async {
      final account = FakeAccount();
      final allocator = LineAllocator(account: account);
      final line = await allocator.lineFor(UserPath.access);
      expect(line.extension, '7001');
      expect(line.publicNumber, '+918043513852');
      expect(line.incomingEnabled, isFalse);
      expect(account.sent, {'mode': 'access'});
      allocator.dispose();
    },
  );
  test(
    'assistant requests server verification and receives a dedicated number',
    () async {
      final account = FakeAccount()
        ..result = {
          'extension': '7002',
          'publicNumber': '+918043513853',
          'mode': 'assistant',
          'incomingEnabled': true,
        };
      final allocator = LineAllocator(account: account);
      final line = await allocator.lineFor(UserPath.assistant);
      expect(account.sent, {'mode': 'assistant'});
      expect(line.incomingEnabled, isTrue);
      expect(line.publicNumber, '+918043513853');
      allocator.dispose();
    },
  );
  test(
    'unverified payment or unavailable inventory has no fallback number',
    () async {
      final account = FakeAccount()
        ..failure = const AccountFailure('Payment not confirmed');
      final allocator = LineAllocator(account: account);
      await expectLater(
        allocator.lineFor(UserPath.assistant),
        throwsA(isA<AccountFailure>()),
      );
      allocator.dispose();
    },
  );
  test('rejects a response enabling incoming calls on an access account', () {
    expect(
      () => AssignedLine.fromJson({
        'extension': '7001',
        'publicNumber': '+918043513852',
        'mode': 'access',
        'incomingEnabled': true,
      }),
      throwsA(isA<AccountFailure>()),
    );
  });
  test('rejects wrong account type and malformed endpoint', () async {
    final account = FakeAccount();
    final allocator = LineAllocator(account: account);
    await expectLater(
      allocator.lineFor(UserPath.assistant),
      throwsA(isA<AccountFailure>()),
    );
    account.result['extension'] = '7001\r\n';
    await expectLater(
      allocator.lineFor(UserPath.access),
      throwsA(isA<AccountFailure>()),
    );
    allocator.dispose();
  });
}
