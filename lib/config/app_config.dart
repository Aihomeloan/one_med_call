/// Build-time settings, passed in with
///   --dart-define-from-file=dart_defines.json
class AppConfig {
  static const relayUrl = String.fromEnvironment(
    'RELAY_URL',
    defaultValue: 'https://onemedcall-relay.goldenapexapps.workers.dev',
  );

  /// Only blocks casual abuse of the relay. Real protection is end-to-end
  /// encryption on the phones plus single-use codes and roles on the relay.
  static const appSecret = String.fromEnvironment('APP_SECRET');

  static bool get isConfigured => appSecret.isNotEmpty;
}
