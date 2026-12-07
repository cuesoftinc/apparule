import 'dart:convert';

import 'package:apparule/src/features/earnings/data/earnings_repository_api.dart';
import 'package:apparule/src/features/earnings/domain/earnings.dart';
import 'package:apparule/src/features/earnings/domain/earnings_exception.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

void main() {
  late StubAdapter adapter;
  late Dio dio;
  late Map<String, Object?> me;
  late List<Map<String, Object?>> payoutReads;

  EarningsRepositoryApi build({String? country = 'NG'}) =>
      EarningsRepositoryApi(
        dio: dio,
        country: country,
        pollInterval: Duration.zero,
        pollAttempts: 3,
      );

  setUp(() {
    me = {
      'id': 'u-1',
      'username': 'iyabo.asooke',
      'display_name': 'Iyabo Ojo',
      'designer': {'enabled': true},
    };
    payoutReads = [
      {
        'kyc_state': 'verified',
        'bank_code': '058',
        'bank_name': 'GTBank',
        'account_last4': '1234',
        'account_name': 'IYABO OJO',
        'provider_ref': 'RCP_1',
      },
    ];
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    adapter = StubAdapter((options, body) {
      switch (options.path) {
        case '/api/v1/me':
          return stubJson(200, me);
        case '/api/v1/designer/payout-account':
          if (options.method == 'POST') return stubJson(202, {});
          final next = payoutReads.length > 1
              ? payoutReads.removeAt(0)
              : payoutReads.first;
          return stubJson(200, next);
        case '/api/v1/designer/payout-account/resolve':
          return stubJson(202, {});
        case '/api/v1/designer-profile':
          return stubJson(201, {});
        case '/api/v1/designer/banks':
          return switch (options.queryParameters['country']) {
            'GH' => stubJson(200, {
              'items': [
                {'code': '040100', 'name': 'GCB Bank', 'country': 'GH'},
              ],
            }),
            _ => stubJson(200, {
              'items': [
                {
                  'code': '058',
                  'name': 'Guaranty Trust Bank',
                  'country': 'NG',
                },
                {'code': '057', 'name': 'Zenith Bank', 'country': 'NG'},
              ],
            }),
          };
        case '/api/v1/designer/earnings':
          return stubJson(200, {
            'balance_cents': 1200000,
            'pending_cents': 300000,
            'currency': 'NGN',
            'transactions': [
              {
                'id': 't-1',
                'kind': 'payout',
                'amount_cents': 900000,
                'created_at': '2026-12-01T10:00:00Z',
                'order_number': 'APR-1',
                'provider_ref': 'TRF_1',
              },
              {
                'id': 't-2',
                'kind': 'escrow_held',
                'amount_cents': 300000,
                'created_at': '2026-12-02T10:00:00Z',
              },
              {
                'id': 't-3',
                'kind': 'fee_line',
                'amount_cents': -30000,
                'created_at': '2026-12-02T10:00:00Z',
              },
            ],
          });
      }
      return stubJson(404, {});
    });
    dio.httpClientAdapter = adapter;
  });

  test(
    'status reads a verified account off /me and the payout route',
    () async {
      final status = await build().status();

      expect(status.enabled, isTrue);
      expect(status.username, 'iyabo.asooke');
      expect(status.payoutAccount?.kycState, KycState.verified);
      expect(status.payoutAccount?.bankCode, '058');
      expect(status.payoutAccount?.accountLast4, '1234');
    },
  );

  test(
    'status without a designer profile never reads the payout route',
    () async {
      me = {'id': 'u-1', 'designer': null};

      final status = await build().status();

      expect(status.enabled, isFalse);
      expect(
        adapter.requests.where((r) => r.options.path.contains('payout')),
        isEmpty,
      );
    },
  );

  test('status maps an unattached account to none', () async {
    payoutReads = [
      {'kyc_state': 'none'},
    ];

    expect((await build().status()).payoutAccount, isNull);
  });

  test(
    'enableDesigner posts name and bio only, then re-reads status',
    () async {
      final status = await build().enableDesigner(
        username: 'ignored',
        displayName: ' Iyabo Ojo ',
        bio: 'Tailor',
      );

      final post = adapter.requests.firstWhere(
        (r) => r.options.path == '/api/v1/designer-profile',
      );
      expect(jsonDecode(post.body), {
        'display_name': 'Iyabo Ojo',
        'bio': 'Tailor',
      });
      expect(status.enabled, isTrue);
    },
  );

  test('enableDesigner rejects a blank name without a call', () async {
    await expectLater(
      build().enableDesigner(username: 'u', displayName: '  '),
      throwsA(
        isA<EarningsException>().having(
          (e) => e.code,
          'code',
          EarningsErrorCode.validationFailed,
        ),
      ),
    );
    expect(adapter.requests, isEmpty);
  });

  test("banks are the provider's for the phone's country", () async {
    final banks = await build().banks();

    expect(banks.map((b) => b.code), ['058', '057']);
    expect(banks.first.name, 'Guaranty Trust Bank');
    expect(
      (await build(country: 'GH').banks()).map((b) => b.name),
      ['GCB Bank'],
    );
    expect(
      adapter.requests
          .where((r) => r.options.path == '/api/v1/designer/banks')
          .map((r) => r.options.queryParameters['country']),
      ['NG', 'GH'],
    );
  });

  test('no region lists no banks and calls nothing', () async {
    expect(await build(country: null).banks(), isEmpty);
    expect(adapter.requests, isEmpty);
  });

  group('resolveBank', () {
    test('polls past pending until the name arrives', () async {
      payoutReads = [
        {'kyc_state': 'pending'},
        {'kyc_state': 'pending', 'account_name': 'IYABO OJO'},
      ];

      final resolution = await build().resolveBank('058', '0123456789');

      expect(resolution.accountName, 'IYABO OJO');
      final post = adapter.requests.firstWhere(
        (r) => r.options.path.endsWith('/resolve'),
      );
      expect(jsonDecode(post.body), {
        'country': 'NG',
        'bank_code': '058',
        'account_number': '0123456789',
      });
    });

    test('a refusal reason is a resolution failure', () async {
      payoutReads = [
        {'kyc_state': 'none', 'reason': 'account_not_found'},
      ];

      await expectLater(
        build().resolveBank('058', '0123456789'),
        throwsA(
          isA<EarningsException>().having(
            (e) => e.code,
            'code',
            EarningsErrorCode.bankResolutionFailed,
          ),
        ),
      );
    });

    test('never resolving ends in a failure after the poll budget', () async {
      payoutReads = [
        {'kyc_state': 'pending'},
      ];

      await expectLater(
        build().resolveBank('058', '0123456789'),
        throwsA(isA<EarningsException>()),
      );
      final reads = adapter.requests.where(
        (r) =>
            r.options.method == 'GET' &&
            r.options.path == '/api/v1/designer/payout-account',
      );
      expect(reads, hasLength(3));
    });

    test('empty input is a validation failure with no call', () async {
      await expectLater(
        build().resolveBank('', ''),
        throwsA(isA<EarningsException>()),
      );
      expect(adapter.requests, isEmpty);
    });
  });

  test('attachPayoutAccount posts then returns the fresh status', () async {
    final status = await build().attachPayoutAccount('058', '0123456789');

    final post = adapter.requests.firstWhere(
      (r) =>
          r.options.method == 'POST' &&
          r.options.path == '/api/v1/designer/payout-account',
    );
    expect(jsonDecode(post.body), {
      'country': 'NG',
      'bank_code': '058',
      'account_number': '0123456789',
    });
    expect(status.payoutAccount?.bankName, 'GTBank');
    expect(status.payoutAccount?.bankCode, '058');
  });

  test('earnings maps balances and entry kinds', () async {
    final earnings = await build().earnings();

    expect(earnings.availableCents, 1200000);
    expect(earnings.pendingCents, 300000);
    expect(earnings.transactions.map((t) => t.kind), [
      EarningsEntryKind.payout,
      EarningsEntryKind.escrowHeld,
      EarningsEntryKind.feeLine,
    ]);
    expect(earnings.transactions[1].held, isTrue);
    expect(earnings.transactions[0].orderNumber, 'APR-1');
  });

  test('earnings 403 is designerProfileRequired', () async {
    dio.httpClientAdapter = StubAdapter(
      (options, body) => stubJson(403, {'error': 'designer_profile_required'}),
    );

    await expectLater(
      build().earnings(),
      throwsA(
        isA<EarningsException>().having(
          (e) => e.code,
          'code',
          EarningsErrorCode.designerProfileRequired,
        ),
      ),
    );
  });

  test('requestPayout is unsupported: payouts settle server-side', () {
    expect(build().canRequestPayout, isFalse);
    expect(() => build().requestPayout(), throwsUnsupportedError);
  });
}
