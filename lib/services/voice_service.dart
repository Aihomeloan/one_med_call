import 'dart:io' show Platform;
import 'package:flutter/services.dart';

/// "Hey Siri, Team Call with 1MedCall": Siri asks for the message and
/// opens the app. The iPhone side keeps the words until the app picks
/// them up here; nothing is sent until the person taps Send.
class VoiceService {
  static const _ch = MethodChannel('onemedcall/voice');

  /// The message Siri heard, if there's one waiting (then it's cleared).
  static Future<String?> takePending() async {
    if (!Platform.isIOS) return null;
    try {
      final m = await _ch.invokeMethod<String>('takePending');
      return (m == null || m.trim().isEmpty) ? null : m.trim();
    } catch (_) {
      return null;
    }
  }

  /// Called when Siri hands over a message while the app is already open.
  static void listen(void Function() onPending) {
    if (!Platform.isIOS) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'voicePending') onPending();
      return null;
    });
  }
}
