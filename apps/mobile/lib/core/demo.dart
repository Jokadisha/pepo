part of 'api.dart';

/// Isolated fixture store. It never forwards simulated orders to the server.
class Demo {
  static const vault = FlutterSecureStorage();
  static const key = 'mpepo.demo.v1';
  static const fees = {'lounge': 45, 'assistance': 25, 'extra_bag': 35};
  static const fares = {
    'FIH': 0,
    'FBM': 145,
    'FKI': 120,
    'KGL': 190,
    'NBO': 230,
    'JNB': 280,
    'ADD': 260,
    'ABJ': 320,
  };
  static Future<void>? queue;
  static int get now => DateTime.now().millisecondsSinceEpoch ~/ 1000;
  static List<Json> offers(Json trip) {
    final legs = (trip['legs'] as List?)?.cast<Json>() ?? [trip];
    int fare = 0;
    for (final leg in legs) {
      if (leg['origin'] == leg['destination']) throw ApiError(422);
      fare += fares[leg['origin']]! + fares[leg['destination']]!;
    }
    final units =
        (trip['adults'] as int) * 100 +
        (trip['children'] as int? ?? 0) * 75 +
        (trip['infants'] as int? ?? 0) * 10;
    final multiplier =
        (trip['inbound'] == null ? 1 : 2) *
        (trip['cabin'] == 'Business' ? 2 : 1);
    return [
      for (int i = 0; i < 3; i++)
        {
          'slot': i,
          'currency': 'USD',
          'simulated': true,
          'outbound': ['08:15', '12:35', '16:40'][i],
          'returning': trip['inbound'] == null
              ? null
              : ['14:30', '16:45', '18:20'][i],
          'total': ((fare + 20 * i * legs.length) * units * multiplier / 100)
              .round(),
        },
    ];
  }

  static Future<dynamic> call(String path, Json? data, String? method) {
    if (path == 'flights/search') return Future.value(offers(data!));
    if (path == 'services')
      return Future.value({'per_adult_per_booking_usd': fees});
    final task = (queue ?? Future<void>.value()).then(
      (_) => run(path, data, method),
    );
    final tail = task.then<void>((_) {}, onError: (Object _) {});
    queue = tail;
    tail.then((_) {
      if (identical(queue, tail)) queue = null;
    });
    return task;
  }

  static Future<dynamic> run(String path, Json? data, String? method) async {
    if (path == 'reset-demo') {
      await vault.delete(key: key);
      return {};
    }
    final db =
        jsonDecode(await vault.read(key: key) ?? '{"orders":{}}') as Json;
    final orders = db['orders'] as Json;
    final uri = Uri.parse(path);
    final parts = uri.pathSegments;
    final rows = orders.values.cast<Json>().toList().reversed.toList();
    for (final b in rows) {
      if (b['status'] == 'simulation' && now >= b['expires_at'])
        b['status'] = 'expired';
    }
    Future<dynamic> save(dynamic value) async {
      await vault.write(key: key, value: jsonEncode(db));
      return value;
    }

    if (path == 'me')
      return method == 'PUT'
          ? save(db['profile'] = data)
          : {'profile': db['profile']};
    if (path == 'me/rewards')
      return {
        'points': rows
            .where((b) => b['status'] == 'confirmed_demo')
            .fold<int>(0, (n, b) => n + (b['total'] as int)),
      };
    if (uri.path == 'me/notifications')
      return {
        'items': [
          for (final b in rows)
            for (final e in (b['events'] as List).reversed)
              {
                ...e as Json,
                'booking_id': b['id'],
                'reference': b['reference'],
              },
        ],
      };
    if (uri.path == 'bookings' && data == null)
      return {'items': rows, 'next': null};
    if (path == 'bookings' && data != null) {
      final id = data['request_id'] as String;
      if (orders[id] != null) return orders[id];
      final trip = data['trip'] as Json;
      final offer = offers(trip)[data['slot']];
      final extras = <String, int>{
        for (final s in data['services']) s: fees[s]! * (trip['adults'] as int),
      };
      final total = extras.values.fold<int>(offer['total'], (a, b) => a + b);
      if (total != data['expected_total']) throw ApiError(409);
      return save(
        orders[id] = {
          'id': id,
          'reference': 'DEMO-${id.substring(0, 8).toUpperCase()}',
          'trip': trip,
          'offer': offer,
          'fees': extras,
          'total': total,
          'status': 'simulation',
          'expires_at': now + 900,
          'passengers': [],
          'events': [
            {'type': 'created', 'at': now},
          ],
        },
      );
    }
    final b = orders[parts[1]] as Json?;
    if (b == null) throw ApiError(404);
    if (parts.length == 2) return b;
    if (parts.last == 'cancel') {
      if (b['status'] == 'cancelled') return b;
      if (b['status'] == 'expired') throw ApiError(409);
      if (b['payment'] != null) b['payment']['status'] = 'refunded_demo';
      b['status'] = 'cancelled';
    } else {
      if (b['status'] != 'simulation') throw ApiError(409);
      if (parts.last == 'passengers') {
        b['passengers'] = data!['passengers'];
        return save(b);
      }
      if (parts.last != 'simulate' ||
          data!['expected_total'] != b['total'] ||
          (b['passengers'] as List).isEmpty)
        throw ApiError(409);
      b['payment'] = {'method': data['method'], 'status': 'paid_demo'};
      b['status'] = 'confirmed_demo';
    }
    b['events'].add({'type': b['status'], 'at': now});
    return save(b);
  }
}
