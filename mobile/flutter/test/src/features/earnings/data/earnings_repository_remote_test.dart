import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/features/earnings/data/earnings_repository_remote.dart';
import 'package:apparule/src/features/earnings/domain/earnings.dart';
import 'package:apparule/src/features/earnings/domain/earnings_exception.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Dio dio;
  late _MockAdapter adapter;
  late EarningsRepositoryRemote repository;
  final fixedNow = DateTime.utc(2026, 7, 22, 12, 0);

  setUp(() {
    dio = Dio(BaseOptions(baseUrl: 'https://api.test'));
    adapter = _MockAdapter();
    dio.httpClientAdapter = adapter;
    repository = EarningsRepositoryRemote(
      dio: dio,
      now: () => fixedNow,
      pollInterval: Duration.zero,
    );
  });

  group('status and banks', () {
    test('status returns disabled when server responds 403 or 404', () async {
      adapter.onGet('/api/v1/designer/status', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'designer_profile_required',
              'message': 'Not a designer',
            },
          }),
          403,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final status = await repository.status();
      expect(status.enabled, isFalse);
      expect(status.payoutAccount, isNull);
    });

    test('status parses enabled designer and payout account', () async {
      adapter.onGet('/api/v1/designer/status', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'enabled': true,
            'username': 'amara.designs',
            'display_name': 'Amara Okafor',
            'bio': 'Luxury bespoke',
            'payout_account': <String, dynamic>{
              'bank_code': '058',
              'bank_name': 'GTBank',
              'account_last4': '4521',
              'account_name': 'AMARA OKAFOR',
              'provider_ref': 'PSTK-RCP-4521',
              'kyc_state': 'verified',
            },
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final status = await repository.status();
      expect(status.enabled, isTrue);
      expect(status.username, 'amara.designs');
      expect(status.displayName, 'Amara Okafor');
      expect(status.payoutAccount?.bankName, 'GTBank');
      expect(status.payoutAccount?.kycState, KycState.verified);
    });

    test('banks returns standard Nigerian bank options', () async {
      final banks = await repository.banks();
      expect(banks, isNotEmpty);
      expect(banks.first.code, '058');
      expect(banks.first.name, 'GTBank');
    });
  });

  group('enableDesigner and validation', () {
    test('enableDesigner throws on empty username or displayName', () async {
      expect(
        () => repository.enableDesigner(
          username: ' ',
          displayName: 'Test',
        ),
        throwsA(
          isA<EarningsException>().having(
            (e) => e.code,
            'code',
            EarningsErrorCode.validationFailed,
          ),
        ),
      );

      expect(
        () => repository.enableDesigner(
          username: 'valid',
          displayName: ' ',
        ),
        throwsA(
          isA<EarningsException>().having(
            (e) => e.code,
            'code',
            EarningsErrorCode.validationFailed,
          ),
        ),
      );
    });

    test('enableDesigner posts to /api/v1/designer-profile', () async {
      adapter.onPost('/api/v1/designer-profile', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['username'], 'kiki.adeyemi');
        expect(data['display_name'], 'Kiki Adeyemi');
        expect(data['bio'], 'Bridal & Aso-Ebi');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'enabled': true,
            'username': 'kiki.adeyemi',
            'display_name': 'Kiki Adeyemi',
            'bio': 'Bridal & Aso-Ebi',
          }),
          201,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final status = await repository.enableDesigner(
        username: 'kiki.adeyemi',
        displayName: 'Kiki Adeyemi',
        bio: 'Bridal & Aso-Ebi',
      );

      expect(status.enabled, isTrue);
      expect(status.username, 'kiki.adeyemi');
      expect(status.displayName, 'Kiki Adeyemi');
    });
  });

  group('resolveBank with 202 pending poll and mismatch', () {
    test('resolveBank validates input length and code', () async {
      expect(
        () => repository.resolveBank('', '0123456789'),
        throwsA(
          isA<EarningsException>().having(
            (e) => e.code,
            'code',
            EarningsErrorCode.validationFailed,
          ),
        ),
      );

      expect(
        () => repository.resolveBank('058', '123'),
        throwsA(
          isA<EarningsException>().having(
            (e) => e.code,
            'code',
            EarningsErrorCode.validationFailed,
          ),
        ),
      );
    });

    test('resolveBank resolves immediately when 200 returned', () async {
      adapter.onPost('/api/v1/designer/payout-account/resolve', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['bank_code'], '058');
        expect(data['account_number'], '0123456789');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'account_name': 'KIKI ADEYEMI',
            'bank_code': '058',
            'account_number': '0123456789',
            'kyc_state': 'verified',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final resolution = await repository.resolveBank('058', '0123456789');
      expect(resolution.accountName, 'KIKI ADEYEMI');
      expect(resolution.bankCode, '058');
      expect(resolution.accountNumber, '0123456789');
    });

    test('resolveBank handles 202 pending and polls until resolved', () async {
      var pollCount = 0;

      adapter.onPost('/api/v1/designer/payout-account/resolve', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'kyc_state': 'pending',
          }),
          202,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onGet('/api/v1/designer/payout-account', (options) {
        pollCount++;
        if (pollCount == 1) {
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'kyc_state': 'pending',
            }),
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>[Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'kyc_state': 'verified',
            'account_name': 'KIKI ADEYEMI',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final resolution = await repository.resolveBank('058', '0123456789');
      expect(resolution.accountName, 'KIKI ADEYEMI');
      expect(pollCount, 2);
    });

    test('resolveBank throws bankResolutionFailed on mismatch', () async {
      adapter.onPost('/api/v1/designer/payout-account/resolve', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'kyc_state': 'pending',
          }),
          202,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onGet('/api/v1/designer/payout-account', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'kyc_state': 'failed',
            'reason': 'name_mismatch',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      expect(
        () => repository.resolveBank('058', '0012345678'),
        throwsA(
          isA<EarningsException>().having(
            (e) => e.code,
            'code',
            EarningsErrorCode.bankResolutionFailed,
          ),
        ),
      );
    });
  });

  group('attachPayoutAccount, earnings and requestPayout', () {
    test('attachPayoutAccount posts and returns updated status', () async {
      adapter.onPost('/api/v1/designer/payout-account', (options) {
        final data = options.data as Map<String, dynamic>;
        expect(data['bank_code'], '058');
        expect(data['account_number'], '0123454521');
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'bank_code': '058',
            'bank_name': 'GTBank',
            'account_last4': '4521',
            'account_name': 'KIKI ADEYEMI',
            'provider_ref': 'PSTK-RCP-54521',
            'kyc_state': 'verified',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      adapter.onGet('/api/v1/designer/status', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'enabled': true,
            'username': 'kiki.adeyemi',
            'display_name': 'Kiki Adeyemi',
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final status = await repository.attachPayoutAccount(
        '058',
        '0123454521',
      );
      expect(status.enabled, isTrue);
      expect(status.payoutAccount?.accountLast4, '4521');
      expect(status.payoutAccount?.bankName, 'GTBank');
      expect(status.payoutAccount?.kycState, KycState.verified);
    });

    test('earnings throws designer_profile_required on 403', () async {
      adapter.onGet('/api/v1/designer/earnings', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'error': <String, dynamic>{
              'code': 'designer_profile_required',
              'message': 'Enable designer profile first',
            },
          }),
          403,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      expect(
        () => repository.earnings(),
        throwsA(
          isA<EarningsException>().having(
            (e) => e.code,
            'code',
            EarningsErrorCode.designerProfileRequired,
          ),
        ),
      );
    });

    test('earnings parses ledger and balances', () async {
      adapter.onGet('/api/v1/designer/earnings', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'available_cents': 8250000,
            'pending_cents': 4500000,
            'currency': 'NGN',
            'transactions': <dynamic>[
              <String, dynamic>{
                'id': 'txn-payout-1',
                'kind': 'payout',
                'amount_cents': -5580000,
                'currency': 'NGN',
                'created_at': '2026-07-16T10:00:00Z',
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final earnings = await repository.earnings();
      expect(earnings.availableCents, 8250000);
      expect(earnings.pendingCents, 4500000);
      expect(earnings.transactions, hasLength(1));
      expect(earnings.transactions.first.amountCents, -5580000);
    });

    test('requestPayout posts to payouts endpoint and returns updated ledger',
        () async {
      adapter.onPost('/api/v1/designer/payouts', (options) {
        return ResponseBody.fromString(
          jsonEncode(<String, dynamic>{
            'available_cents': 0,
            'pending_cents': 4500000,
            'transactions': <dynamic>[
              <String, dynamic>{
                'id': 'txn-payout-2',
                'kind': 'payout',
                'amount_cents': -8250000,
                'held': true,
              },
            ],
          }),
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>[Headers.jsonContentType],
          },
        );
      });

      final earnings = await repository.requestPayout();
      expect(earnings.availableCents, 0);
      expect(earnings.transactions, hasLength(1));
      expect(earnings.transactions.first.held, isTrue);
    });
  });
}

class _MockAdapter implements HttpClientAdapter {
  final Map<String, ResponseBody Function(RequestOptions options)> _handlers =
      <String, ResponseBody Function(RequestOptions options)>{};

  void onGet(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['GET $path'] = handler;
  }

  void onPost(
    String path,
    ResponseBody Function(RequestOptions options) handler,
  ) {
    _handlers['POST $path'] = handler;
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final key = '${options.method} ${options.path}';
    final handler = _handlers[key];
    if (handler != null) {
      return handler(options);
    }

    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{
        'error': <String, dynamic>{
          'code': 'not_found',
          'message': 'No mock for $key',
        },
      }),
      404,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
