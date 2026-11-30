import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/sign_config.dart';

/// Names the Indian Sign Language sign in a single camera frame.
///
/// One frame at a time, deliberately. Recognising a *sequence* is the harder
/// problem and belongs downstream, in [GlossBuilder], where several frames vote
/// on what was signed — that way a wrong guess on one frame costs nothing, and
/// the model can be swapped without touching how sentences are built.
class SignRecogniser {
  SignRecogniser({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  bool _warned = false;

  bool get configured => SignConfig.configured;

  /// The sign in [jpeg], or null if there isn't one we're sure enough about.
  ///
  /// Never throws. A frame that fails to reach the recogniser is treated as a
  /// frame with no sign in it: the user keeps signing, and a dropped frame
  /// costs a fraction of a second rather than the sentence.
  Future<String?> read(Uint8List jpeg) async {
    if (!configured) return null;
    try {
      final response = await _client
          .post(
            SignConfig.endpoint,
            headers: const {
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            body: base64Encode(jpeg),
          )
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) {
        _noteOnce('sign recogniser said ${response.statusCode}');
        return null;
      }
      return _best(response.body);
    } catch (error) {
      _noteOnce('sign recogniser unreachable: $error');
      return null;
    }
  }

  /// The most confident prediction in a Roboflow detection response.
  @visibleForTesting
  static String? bestOf(String body) => _best(body);

  static String? _best(String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final predictions = decoded['predictions'];
    if (predictions is! List) return null;

    String? best;
    var confidence = SignConfig.minimumConfidence;
    for (final prediction in predictions) {
      if (prediction is! Map) continue;
      final raw = prediction['confidence'];
      final score = raw is num ? raw.toDouble() : 0.0;
      final label = (prediction['class'] as Object?)?.toString().trim();
      if (label == null || label.isEmpty) continue;
      if (score >= confidence) {
        confidence = score;
        best = label;
      }
    }
    return best;
  }

  /// Once per session: a recogniser that is down should not fill the log at
  /// five frames a second.
  void _noteOnce(String message) {
    if (_warned) return;
    _warned = true;
    debugPrint('[sign] $message');
  }

  void dispose() => _client.close();
}
