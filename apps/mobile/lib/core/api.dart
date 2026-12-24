import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';

part 'demo.dart';

typedef Json = Map<String, dynamic>;

class Api {
  static const offline =
      bool.fromEnvironment("MPEPO_OFFLINE") && !travelport && !firebase;
  static const travelport = bool.fromEnvironment('TRAVELPORT_PP');
  static const firebase = bool.fromEnvironment('FIREBASE_AUTH');
  static const base = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  static Future<dynamic> call(String path, [Json? data, String? method]) async {
    if (offline) return Demo.call(path, data, method);
    final uri = Uri.parse('$base/v1/$path');
    if (firebase && uri.scheme != 'https') throw StateError('HTTPS requis');
    final request = http.Request(method ?? (data == null ? 'GET' : 'POST'), uri)
      ..followRedirects = false;
    if (firebase) {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token == null) throw StateError('Session expirée');
      request.headers['Authorization'] = 'Bearer $token';
    }
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(data));
    }
    final response = await request
        .send()
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 55));
    if (response.statusCode != 200) throw ApiError(response.statusCode);
    return jsonDecode(utf8.decode(response.bodyBytes));
  }
}

class ApiError implements Exception {
  final int code;
  ApiError(this.code);
}
