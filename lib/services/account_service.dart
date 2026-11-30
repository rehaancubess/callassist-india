import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import 'firebase_gateway.dart';
import '../data/film_script.dart';
import 'sip_service.dart';

class AccountFailure implements Exception {
  const AccountFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Account operations succeed only after the server confirms them.
class AccountService {
  AccountService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  static const baseUrl = String.fromEnvironment(
    'ACCOUNT_API_URL',
    defaultValue:
        'https://callassist-account-api-920252568344.asia-south1.run.app',
  );

  Future<Map<String, dynamic>> request(
    String method,
    String path, [
    Map<String, dynamic>? data,
  ]) async {
    final base = Uri.tryParse(baseUrl);
    if (base == null || base.scheme != 'https' || base.host.isEmpty) {
      throw const AccountFailure(
        'Account services are not available in this build. Contact rehaancubes@gmail.com.',
      );
    }
    if (!FirebaseGateway.ready) {
      throw const AccountFailure('Please sign in to manage your account.');
    }
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null) throw const AccountFailure('Please sign in again.');
    final request = http.Request(method, base.resolve(path))
      ..headers.addAll({
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      });
    if (data != null) request.body = jsonEncode(data);
    try {
      final response = await http.Response.fromStream(
        await _client.send(request),
      ).timeout(const Duration(seconds: 60));
      final result = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode >= 400) {
        throw AccountFailure(result['error'] as String? ?? 'Please try again.');
      }
      return result;
    } on AccountFailure {
      rethrow;
    } catch (_) {
      throw const AccountFailure(
        'Could not reach account services. Please try again.',
      );
    }
  }

  Future<void> setRetention(AppState state, TranscriptRetention value) async {
    await request('PUT', '/v1/retention', {'retention': value.name});
    state.retention = value;
    if (value == TranscriptRetention.afterCall) state.deleteAllTranscripts();
  }

  Future<void> deleteTranscripts(AppState state) async {
    await request('DELETE', '/v1/transcripts');
    state.deleteAllTranscripts();
  }

  Future<void> export(AppState state, Rect origin) async {
    final data = await request('GET', '/v1/export');
    data['device'] = state.exportLocalData();
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            Uint8List.fromList(
              utf8.encode(const JsonEncoder.withIndent('  ').convert(data)),
            ),
            mimeType: 'application/json',
          ),
        ],
        fileNameOverrides: ['callassist-india-data.json'],
        sharePositionOrigin: origin,
      ),
    );
  }

  Future<String> sendDeletionCode() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user?.phoneNumber == null) {
      throw const AccountFailure('Please sign in again.');
    }
    final result = Completer<String>();
    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: user!.phoneNumber!,
      verificationCompleted: (credential) async {
        try {
          await user.reauthenticateWithCredential(credential);
          if (!result.isCompleted) result.complete('');
        } catch (_) {
          if (!result.isCompleted) {
            result.completeError(
              const AccountFailure('Phone verification failed. Please retry.'),
            );
          }
        }
      },
      verificationFailed: (_) {
        if (!result.isCompleted) {
          result.completeError(
            const AccountFailure(
              'Could not send a verification code. Please retry.',
            ),
          );
        }
      },
      codeSent: (id, _) {
        if (!result.isCompleted) result.complete(id);
      },
      codeAutoRetrievalTimeout: (_) {},
    );
    return result.future.timeout(
      const Duration(seconds: 75),
      onTimeout: () =>
          throw const AccountFailure('Verification timed out. Please retry.'),
    );
  }

  Future<void> deleteAccount(
    AppState state,
    String verificationId,
    String code,
  ) async {
    if (verificationId.isNotEmpty) {
      await FirebaseAuth.instance.currentUser!.reauthenticateWithCredential(
        PhoneAuthProvider.credential(
          verificationId: verificationId,
          smsCode: code.trim(),
        ),
      );
    }
    await FirebaseAuth.instance.currentUser?.getIdToken(true);
    await request('DELETE', '/v1/account');
    state.signOut();
    await state.clearAccountStorage();
  }

  /// Reads a request into a plan, over HTTPS rather than the SIP connection.
  ///
  /// The assistant places its calls from the server, so asking for one has no
  /// business depending on whether this handset is registered — which is
  /// exactly what used to break it. It also lifts the 1024-byte cap that SIP
  /// MESSAGE imposed, so a long request with a full contact list no longer has
  /// to be gzipped, base64'd, and trimmed to fit.
  ///
  /// Nothing is dialled. The plan comes back to be confirmed.
  Future<RequestPlan?> planRequest(
    String request, {
    List<Contact> contacts = const [],
  }) async {
    if (request.trim().isEmpty) return null;
    final result = await this.request('POST', '/v1/assistant/plan', {
      'request': request.trim(),
      'contacts': [
        for (final contact in contacts)
          {
            'id': contact.id,
            'name': contact.name,
            'phone': contact.phone,
            'role': ?contact.role,
          },
      ],
    });
    final plan = result['plan'];
    return plan is Map<String, dynamic> ? RequestPlan.fromMap(plan) : null;
  }

  /// Asks CallCentral to ring [phone] and do what [request] describes.
  ///
  /// Returns once the server has accepted the job, not once the call is over.
  /// The line is taken from the signed-in account, never sent from here.
  Future<String?> placeCall({
    required String phone,
    required String request,
    String? target,
    String? caller,
    String when = 'now',
    bool autoDecideMinor = true,
    String? language,
    int retryMinutes = 0,
  }) async {
    if (phone.trim().isEmpty || request.trim().isEmpty) return null;
    // Filming: nothing is dialled, and the card comes back from the script.
    if (kFilmMode) return 'film-${DateTime.now().microsecondsSinceEpoch}';
    final result = await this.request('POST', '/v1/assistant/call', {
      'phone': phone.trim(),
      'request': request.trim(),
      'target': ?target,
      'caller': ?caller,
      'when': when,
      'autoDecideMinor': autoDecideMinor,
      // What the user reads, not what the call is held in: the assistant
      // speaks whatever the person who answers speaks.
      'language': ?language,
      // Minutes between tries when nobody picks up; 0 means ring once.
      'retryMinutes': retryMinutes,
    });
    final id = (result['id'] as Object?)?.toString() ?? '';
    return id.isEmpty ? null : id;
  }

  void dispose() => _client.close();
}
