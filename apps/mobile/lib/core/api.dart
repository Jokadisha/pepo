import 'dart:io';
import 'package:http/io_client.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';

typedef Json = Map<String, dynamic>;

class Api {
  static const autonomous = bool.fromEnvironment('MPEPO_PRIVATE');
  static const ca = String.fromEnvironment('MPEPO_CA');
  static const vault = FlutterSecureStorage();
  static const key = 'mpepo.private.operator.v1';
  static const sessionKey = 'mpepo.account.session.v1';
  static String uid = '';
  static const travelport = autonomous || bool.fromEnvironment('TRAVELPORT_PP');
  static const firebase = bool.fromEnvironment('FIREBASE_AUTH');
  static const base = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  static Future<dynamic> call(String path, [Json? data, String? method]) async {
    if (!path.startsWith('flights/travelport/') && !path.startsWith('account/')) throw StateError('Travelport requis');
    final uri = Uri.parse('$base/v1/$path');
    if (firebase && uri.scheme != 'https') throw StateError('HTTPS requis');
    final request = http.Request(method ?? (data == null ? 'GET' : 'POST'), uri)
      ..followRedirects = false;
    if (autonomous) {
      if (uri.scheme != 'https' || ca.isEmpty || uri.port != 18443 || firebase) {
        throw StateError('Configuration HTTPS invalide');
      }
      final token = await vault.read(key: key);
      if (token == null) throw ApiError(401);
      request.headers['Authorization'] = 'Bearer $token';
      final session = await vault.read(key: sessionKey);
      if (session != null) request.headers['X-Mpepo-Session'] = session;
    } else if (firebase) {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token == null) throw StateError('Session expirée');
      request.headers['Authorization'] = 'Bearer $token';
    }
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(data));
    }
    if (autonomous) {
      final tls = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(base64Decode(ca));
      final client = IOClient(HttpClient(context: tls)
        ..connectionTimeout = const Duration(seconds: 12));
      try {
        final response = await client.send(request).then(http.Response.fromStream)
          .timeout(const Duration(seconds: 100));
        if (response.statusCode != 200) throw ApiError(response.statusCode);
        return jsonDecode(utf8.decode(response.bodyBytes));
      } finally {
        client.close();
      }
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
