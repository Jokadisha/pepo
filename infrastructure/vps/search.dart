// Local, single-developer client for the Mpepo sandbox. No generic forwarding.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const routes = {
  'GET /health': '/health',
  'GET /v1/airports': '/v1/airports',
  'POST /v1/flights/travelport/search': '/v1/flights/travelport/search',
  'POST /v1/flights/travelport/price': '/v1/flights/travelport/price',
};

Future<(int, String)> call(String path, String? body) async {
  if (!routes.containsValue(path)) throw ArgumentError();
  const curl = "curl -sS --max-time 43 --unix-socket /opt/mpepo-search-pp/run/api.sock -w '\\n%{http_code}'";
  final post = body == null ? '' : " -H 'Content-Type: application/json' --data-binary @-";
  final p = await Process.start('ssh', [
    '-T', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=6',
    '-o', 'ClearAllForwardings=yes', '-o', 'StrictHostKeyChecking=yes',
    'mpepo-vps', '$curl$post http://localhost$path',
  ]);
  try {
    final output = p.stdout.transform(utf8.decoder).join();
    final errors = p.stderr.forEach(stderr.add);
    if (body != null) p.stdin.add(utf8.encode(body));
    await p.stdin.close();
    final code = await p.exitCode.timeout(const Duration(seconds: 51));
    final text = await output;
    await errors;
    if (code != 0) throw StateError('SSH/curl');
    final index = text.lastIndexOf('\n');
    final data = text.substring(0,index);
    jsonDecode(data);
    return (int.parse(text.substring(index+1).trim()), data);
  } finally {
    p.kill();
  }
}

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 18765);
  var busy = 0;
  print('Mpepo TEST PP sur 127.0.0.1:18765. Ctrl+C pour quitter.');
  server.listen((req) async {
    final res = req.response;
    res.headers.contentType = ContentType.json;
    res.headers.set('Cache-Control','no-store');
    final path = routes['${req.method} ${req.uri.path}'];
    if (path == null || req.uri.hasQuery || req.headers.value('origin') != null ||
        req.headers.host != '127.0.0.1' || busy >= 3) {
      res.statusCode = busy >= 3 ? 429 : 403;
      await res.close();
      return;
    }
    busy++;
    try {
      String? body;
      if (req.method == 'POST') {
        if (req.headers.contentType?.mimeType != 'application/json' ||
            req.contentLength < 1 || req.contentLength > 4096) {
          throw const FormatException();
        }
        body = await req.transform(utf8.decoder).join().timeout(const Duration(seconds: 5));
        if (jsonDecode(body) is! Map) throw const FormatException();
      }
      final (status, data) = await call(path,body);
      res.statusCode = status;
      res.write(data);
      print('$path HTTP $status');
    } on FormatException {
      res.statusCode = 400;
    } catch (_) {
      res.statusCode = 502;
      res.write('{"detail":"SSH ou API indisponible"}');
      stderr.writeln('Echec Mpepo : $path');
    } finally {
      busy--;
      await res.close();
    }
  });
}
