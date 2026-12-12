import 'dart:convert';
import 'package:http/http.dart' as http;

/// Optional HTTP client connecting the N3ON SNIPER Android APK to a Windows PC
/// running `android/bridge/mt5_bridge.py` alongside MetaTrader 5.

class Mt5BridgeClient {
  final String baseUrl;
  final String token;

  Mt5BridgeClient({required String baseUrl, this.token = ''})
      : baseUrl = baseUrl.endsWith('/')
            ? baseUrl.substring(0, baseUrl.length - 1)
            : baseUrl;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token.isNotEmpty) 'X-N3ON-Token': token,
      };

  Future<(bool ok, String message, Map<String, dynamic>?)> ping() async {
    try {
      final resp = await http
          .get(Uri.parse('$baseUrl/api/health'), headers: _headers)
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode == 200) {
        final j = jsonDecode(resp.body) as Map<String, dynamic>;
        return (
          true,
          'Bridge connected (${j['mode'] ?? 'MT5'} | ${j['company'] ?? 'MT5'})',
          j,
        );
      }
      return (false, 'HTTP ${resp.statusCode}: ${resp.body}', null);
    } catch (e) {
      return (false, 'Cannot reach bridge at $baseUrl ($e)', null);
    }
  }

  Future<Map<String, dynamic>?> fetchState() async {
    try {
      final resp = await http
          .get(Uri.parse('$baseUrl/api/state'), headers: _headers)
          .timeout(const Duration(seconds: 3));
      if (resp.statusCode == 200) {
        return jsonDecode(resp.body) as Map<String, dynamic>;
      }
    } catch (_) {}
    return null;
  }

  Future<bool> sendCommand(String action, {Map<String, dynamic>? payload}) async {
    try {
      final body = <String, dynamic>{'action': action, ...?payload};
      final resp = await http
          .post(
            Uri.parse('$baseUrl/api/command'),
            headers: _headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 4));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}
