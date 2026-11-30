import '../models/models.dart';
import 'account_service.dart';

/// The public number is distinct from the account's private SIP endpoint.
class AssignedLine {
  const AssignedLine({
    required this.extension,
    required this.publicNumber,
    required this.mode,
    this.sipPassword,
    this.sipHost,
    this.sipWebSocketUrl,
  });
  final String extension;
  final String publicNumber;
  final UserPath mode;
  final String? sipPassword;
  final String? sipHost;
  final String? sipWebSocketUrl;
  bool get incomingEnabled => mode == UserPath.assistant;

  factory AssignedLine.fromJson(Map<String, dynamic> data) {
    final extension = data['extension'];
    final number = data['publicNumber'];
    final mode = data['mode'];
    final sip = data['sip'];
    if (sip != null &&
        (sip is! Map ||
            sip['password'] is! String ||
            (sip['password'] as String).isEmpty ||
            sip['host'] is! String ||
            (sip['host'] as String).isEmpty ||
            sip['webSocketUrl'] is! String ||
            ![
              'ws',
              'wss',
            ].contains(Uri.tryParse(sip['webSocketUrl'] as String)?.scheme))) {
      throw const AccountFailure(
        'The calling credentials are not ready. Please retry.',
      );
    }
    if (extension is! String ||
        !RegExp(r'^\d{4,16}$').hasMatch(extension) ||
        number is! String ||
        !RegExp(r'^\+?\d{10,15}$').hasMatch(number) ||
        !['access', 'assistant'].contains(mode) ||
        data['incomingEnabled'] != (mode == 'assistant')) {
      throw const AccountFailure(
        'The calling line is not ready. Please retry.',
      );
    }
    return AssignedLine(
      extension: extension,
      publicNumber: number,
      mode: mode == 'assistant' ? UserPath.assistant : UserPath.access,
      sipPassword: sip?['password'] as String?,
      sipHost: sip?['host'] as String?,
      sipWebSocketUrl: sip?['webSocketUrl'] as String?,
    );
  }
}

/// Only the authenticated backend can allocate inventory or verify payment.
class LineAllocator {
  LineAllocator({AccountService? account})
    : _account = account ?? AccountService();
  final AccountService _account;

  Future<AssignedLine> lineFor(UserPath mode) async {
    final line = AssignedLine.fromJson(
      await _account.request('POST', '/v1/line', {'mode': mode.name}),
    );
    if (line.mode != mode) {
      throw const AccountFailure(
        'The calling account type could not be confirmed.',
      );
    }
    return line;
  }

  void dispose() => _account.dispose();
}
