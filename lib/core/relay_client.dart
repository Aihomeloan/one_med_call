import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

class RelayException implements Exception {
  final int status; // 0 = no connection
  final String code;
  final Map<String, dynamic> body;
  RelayException(this.status, this.code, [this.body = const {}]);

  bool get isOffline => status == 0;

  @override
  String toString() => 'Relay $status: $code';
}

/// Talks to the 1MedCall relay. Only ever sends locked blobs.
class RelayClient {
  final String? token;
  const RelayClient([this.token]);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'X-App-Secret': AppConfig.appSecret,
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) async {
    try {
      final r = await http
          .post(Uri.parse('${AppConfig.relayUrl}$path'),
              headers: _headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 30));
      return _handle(r);
    } on RelayException {
      rethrow;
    } catch (_) {
      throw RelayException(0, 'offline');
    }
  }

  Future<Map<String, dynamic>> get(String path) async {
    try {
      final r = await http
          .get(Uri.parse('${AppConfig.relayUrl}$path'), headers: _headers)
          .timeout(const Duration(seconds: 30));
      return _handle(r);
    } on RelayException {
      rethrow;
    } catch (_) {
      throw RelayException(0, 'offline');
    }
  }

  Map<String, dynamic> _handle(http.Response r) {
    Map<String, dynamic> data = {};
    try {
      final d = jsonDecode(r.body);
      if (d is Map<String, dynamic>) data = d;
    } catch (_) {}
    if (r.statusCode >= 200 && r.statusCode < 300) return data;
    throw RelayException(
        r.statusCode, (data['error'] ?? 'http_${r.statusCode}').toString(), data);
  }
}
