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
  static String? session;
  static const sessionKey = 'mpepo.account.session.v1';
  static String uid = '';
  static const travelport = autonomous || bool.fromEnvironment('TRAVELPORT_PP');
  static const firebase = bool.fromEnvironment('FIREBASE_AUTH');
  static const portable = bool.fromEnvironment('MPEPO_PORTABLE');
  static const configKey = 'mpepo.endpoint.v1';
  static String? endpoint;
  static String? publicCa;
  static String get base => portable ? endpoint ?? '' : configuredBase;
  static const configuredBase = String.fromEnvironment(
    'API_URL',
    defaultValue: 'http://10.0.2.2:8000',
  );

  static (String, String) parseConfig(String raw) {
    final parts = RegExp(r'^https://([0-9.]+):18443\s+(-----BEGIN CERTIFICATE-----[a-zA-Z0-9+/=\s]+-----END CERTIFICATE-----)$').firstMatch(raw.trim());
    if (parts == null || raw.length > 8192) throw const FormatException();
    final address = InternetAddress.tryParse(parts.group(1)!);
    if (address == null || address.type != InternetAddressType.IPv4 || address.isLoopback) {
      throw const FormatException();
    }
    final cert = utf8.encode('${parts.group(2)!}\n');
    SecurityContext(withTrustedRoots: false).setTrustedCertificatesBytes(cert);
    return ('https://${address.address}:18443', base64Encode(cert));
  }

  static Future<void> configure(String raw, {bool save = false}) async {
    if (!portable || !autonomous || firebase) throw StateError('Mode invalide');
    final (address, certificate) = parseConfig(raw);
    if (save) {
      final tls = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(base64Decode(certificate));
      final client = HttpClient(context: tls)..connectionTimeout = const Duration(seconds: 10);
      try {
        final req = await client.getUrl(Uri.parse('$address/v1/account/session'));
        req.followRedirects = false;
        final response = await req.close().timeout(const Duration(seconds: 12));
        if (response.statusCode != 401) throw StateError('Service incompatible');
      } finally {
        client.close(force: true);
      }
      await vault.write(key: configKey, value: raw);
    }
    endpoint = address;
    publicCa = certificate;
  }

  static Future<dynamic> call(String path, [Json? data, String? method]) async {
    if (!path.startsWith('flights/travelport/') && !path.startsWith('account/')) throw StateError('Travelport requis');
    final uri = Uri.parse('$base/v1/$path');
    if (firebase && uri.scheme != 'https') throw StateError('HTTPS requis');
    final request = http.Request(method ?? (data == null ? 'GET' : 'POST'), uri)
      ..followRedirects = false;
    if (autonomous) {
      if (uri.scheme != 'https' || (portable ? publicCa == null : ca.isEmpty) || uri.port != 18443 || firebase) {
        throw StateError('Configuration HTTPS invalide');
      }
      final current = session;
      if (current != null && !['account/login','account/migrate','account/register','account/verify'].contains(path)) {
        request.headers['X-Mpepo-Session'] = current;
      }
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
        ..setTrustedCertificatesBytes(base64Decode(portable ? publicCa! : ca));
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
