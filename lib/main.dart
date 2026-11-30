import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'app.dart';
import 'services/firebase_gateway.dart';
import 'services/native_calls.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (await FirebaseGateway.start()) {
    FirebaseMessaging.onBackgroundMessage(backgroundCallMessage);
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(
      kReleaseMode,
    );
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      if (kReleaseMode) {
        FirebaseCrashlytics.instance.recordError(
          details.exception.runtimeType.toString(),
          details.stack,
          fatal: true,
        );
      }
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      if (kReleaseMode) {
        FirebaseCrashlytics.instance.recordError(
          error.runtimeType.toString(),
          stack,
          fatal: true,
        );
      }
      return true;
    };
  }
  runApp(const CallCentralApp());
}
