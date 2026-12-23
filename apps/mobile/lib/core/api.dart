import 'dart:convert';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

class Api {
  static const travelport = bool.fromEnvironment('TRAVELPORT_PP');
  static const base = String.fromEnvironment('API_URL',
      defaultValue: 'http://10.0.2.2:8000');

  static Future<dynamic> post(String path, Json body) async {
    final response = await http.post(Uri.parse('$base/v1/$path'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body)).timeout(const Duration(seconds: 55));
    if (response.statusCode != 200) {
      throw Exception(response.statusCode);
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }
}
