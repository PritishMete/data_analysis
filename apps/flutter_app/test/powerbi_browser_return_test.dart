import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../lib/core/auth/powerbi_pairing.dart';

void main() {
  for (final entry in {
    401: ReportApprovalFailure.sessionRejected,
    409: ReportApprovalFailure.expired,
    429: ReportApprovalFailure.busy,
    503: ReportApprovalFailure.unavailable,
  }.entries) {
    test('browser approval distinguishes HTTP ${entry.key}', () async {
      final client = MockClient((r) async {
        expect(r.url.pathSegments.last, 'complete');
        return http.Response('private error details', entry.key);
      });
      final service = PowerBiPairing(client, 'https://example.invalid');
      await expectLater(
        service.approve('password.id.fixture', 'access', 'refresh'),
        throwsA(equals(entry.value)),
      );
      client.close();
    });
  }
  for (final cancel in [true, false]) {
    test(
      'automatic return isolates claim capability, cancellation = $cancel',
      () async {
        late Map created;
        var active = true;
        var claims = 0;
        var completed = false;
        final pair = PowerBiPairing(
          MockClient((request) async {
            final b = jsonDecode(request.body) as Map;
            expect(request.url.query, isEmpty);
            switch (request.url.pathSegments.last) {
              case 'create':
                created = b;
                return http.Response(
                  jsonEncode({'transaction_id': b['transaction_id']}),
                  201,
                );
              case 'complete':
                expect(
                  b['completion_capability'],
                  created['completion_capability'],
                );
                expect(b.containsKey('claim_capability'), false);
                completed = true;
                return http.Response('', 204);
              case 'claim':
                expect(b['claim_capability'], created['claim_capability']);
                expect(b.containsKey('completion_capability'), false);
                claims++;
                if (claims == 1) return http.Response('{}', 202);
                expect(completed, true);
                return http.Response('{"refresh_token":"rotated"}', 200);
              default:
                throw StateError('unexpected route');
            }
          }),
          'https://example.invalid',
        );
        String? handoff;
        final result = pair.followBrowser(
          google: true,
          active: () => active,
          interval: const Duration(milliseconds: 5),
          launch: (request, match) {
            expect(request, startsWith('google.$match'));
            expect(
              request,
              isNot(contains(created['claim_capability'] as String)),
            );
            handoff = request;
            if (cancel) active = false;
          },
        );
        if (cancel) {
          await expectLater(result, throwsStateError);
          expect(claims, 0);
        } else {
          await Future<void>.delayed(Duration.zero);
          await pair.approve(handoff!, 'fixture', 'fixture');
          expect(await result, 'rotated');
          expect(claims, 2);
        }
      },
    );
  }
}
