import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tts_bandmate/features/bookings/data/bookings_repository.dart';
import 'package:tts_bandmate/features/bookings/data/models/contract_amendment.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions) handler;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
          RequestOptions o, Stream<Uint8List>? s, Future<void>? c) =>
      handler(o);
}

ResponseBody _json(int status, Object body) => ResponseBody.fromBytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {
        'content-type': ['application/json'],
      },
    );

const _amendmentJson = {
  'id': 7,
  'number': 1,
  'title': 'Amendment No. 1',
  'status': 'sent',
  'summary': [
    'Sat 6/12/2027 – Reception: end 11:00 PM → 11:30 PM',
    'Price: \$5,000.00 → \$5,500.00',
  ],
  'note': 'Extra 30-minute set.',
  'has_pdf': true,
  'signed_at': null,
  'created_at': '2026-12-08T12:00:00+00:00',
  'author': 'Band Owner',
};

void main() {
  test('sendContractAmendment posts only the changes and parses the list',
      () async {
    late RequestOptions captured;
    final dio = Dio(BaseOptions(baseUrl: 'http://test.local'))
      ..httpClientAdapter = _StubAdapter((req) async {
        captured = req;
        return _json(201, {
          'amendment': _amendmentJson,
          'amendments': [_amendmentJson],
        });
      });

    final list = await BookingsRepository(dio).sendContractAmendment(
      1,
      42,
      price: 5500,
      events: const [AmendmentEventChange(eventId: 3, endTime: '23:30')],
      note: 'Extra 30-minute set.',
      signerIds: [9],
      ccIds: [10],
    );

    expect(captured.method, 'POST');
    expect(
        captured.path, '/api/mobile/bands/1/bookings/42/contract/amendments');
    expect(captured.data, {
      'price': 5500.0,
      'events': [
        {'id': 3, 'start_time': null, 'end_time': '23:30'},
      ],
      'note': 'Extra 30-minute set.',
      'signer_ids': [9],
      'cc_ids': [10],
    });
    expect(list.single.title, 'Amendment No. 1');
    expect(list.single.isOpen, isTrue);
    expect(list.single.statusLabel, 'Awaiting signature');
    expect(list.single.summary, hasLength(2));
    expect(list.single.hasPdf, isTrue);
  });

  test('fetch, cancel and view-url hit the amendment endpoints', () async {
    final seen = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'http://test.local'))
      ..httpClientAdapter = _StubAdapter((req) async {
        seen.add('${req.method} ${req.path}');
        if (req.path.endsWith('/view-url')) {
          return _json(200, {'url': 'https://signed.example/pdf'});
        }
        final status = req.path.endsWith('/cancel') ? 'cancelled' : 'sent';
        return _json(200, {
          'amendments': [
            {..._amendmentJson, 'status': status},
          ],
        });
      });
    final repo = BookingsRepository(dio);

    expect((await repo.fetchContractAmendments(1, 42)).single.status, 'sent');
    final cancelled = await repo.cancelContractAmendment(1, 42, 7);
    expect(cancelled.single.isOpen, isFalse);
    expect(await repo.fetchContractAmendmentViewUrl(1, 42, 7),
        'https://signed.example/pdf');

    expect(seen, [
      'GET /api/mobile/bands/1/bookings/42/contract/amendments',
      'POST /api/mobile/bands/1/bookings/42/contract/amendments/7/cancel',
      'GET /api/mobile/bands/1/bookings/42/contract/amendments/7/view-url',
    ]);
  });
}
