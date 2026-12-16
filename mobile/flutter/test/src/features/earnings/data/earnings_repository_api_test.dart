import 'dart:convert';

import 'package:apparule/src/features/earnings/data/earnings_repository_api.dart';
import 'package:apparule/src/features/earnings/domain/earnings.dart';
import 'package:apparule/src/features/earnings/domain/earnings_exception.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

typedef StubReplyOf = ResponseBody Function();

void main() {
  late StubAdapter adapter;
  late Dio dio;
  late Map<String, Object?> me;
  late List<Map<String, Object?>> payoutReads;
  late Map<String, Object?> banks;

  EarningsRepositoryApi build() => EarningsRepositoryApi(
    dio: dio,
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
    banks = {
      'country': 'NG',
      'available': true,
      'items': [
        {'code': '058', 'name': 'Guaranty Trust Bank', 'country': 'NG'},
        {'code': '057', 'name': 'Zenith Bank', 'country': 'NG'},
      ],
    };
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
        case '/api/v1/designer/payout-account/connect/dashboard':
          return stubJson(200, {'url': 'https://connect.stripe.com/express/x'});
        case '/api/v1/designer/banks':
          return stubJson(200, banks);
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
                'currency': 'NGN',
                'created_at': '2026-12-01T10:00:00Z',
                'order_number': 'APR-1',
                'provider_ref': 'TRF_1',
              },
              {
                'id': 't-2',
                'kind': 'escrow_held',
                'amount_cents': 300000,
                'currency': 'NGN',
                'created_at': '2026-12-02T10:00:00Z',
              },
              {
                'id': 't-4',
                'kind': 'payout',
                'state': 'sent',
                'amount_cents': 100000,
                'currency': 'NGN',
                'created_at': '2026-12-02T11:00:00Z',
              },
              {
                'id': 't-5',
                'kind': 'payout',
                'state': 'failed',
                'amount_cents': 50000,
                'currency': 'NGN',
                'created_at': '2026-12-02T12:00:00Z',
              },
              {
                'id': 't-3',
                'kind': 'fee_line',
                'amount_cents': -30000,
                'currency': 'NGN',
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

  test(
    'status carries payouts_available: false only when /me says so',
    () async {
      expect((await build().status()).payoutsAvailable, isTrue);

      payoutReads = [
        {'kyc_state': 'none'},
      ];
      me = {
        ...me,
        'designer': {
          'enabled': true,
          'kyc_complete': false,
          'payouts_available': false,
        },
      };
      final status = await build().status();
      expect(status.enabled, isTrue);
      expect(status.payoutsAvailable, isFalse);

      me = {
        'id': 'u-1',
        'designer': {'enabled': false, 'payouts_available': false},
      };
      expect((await build().status()).payoutsAvailable, isFalse);
    },
  );

  test('status carries paused_at off /me for a paused designer only', () async {
    expect((await build().status()).pausedAt, isNull);

    payoutReads = [
      {'kyc_state': 'none'},
    ];
    me = {
      ...me,
      'designer': {
        'enabled': true,
        'kyc_complete': false,
        'paused_at': '2026-12-01T09:00:00Z',
      },
    };
    expect((await build().status()).pausedAt, DateTime.utc(2026, 12, 1, 9));
  });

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

  test("banks are the provider's for the profile's own country, never the "
      "phone's", () async {
    final served = await build().banks();

    expect(served.country, 'NG');
    expect(served.available, isTrue);
    expect(served.banks.map((b) => b.code), ['058', '057']);
    expect(served.banks.first.name, 'Guaranty Trust Bank');
    final read = adapter.requests.singleWhere(
      (r) => r.options.path == '/api/v1/designer/banks',
    );
    // The app names no country: the server reads the account's own.
    expect(read.options.queryParameters, isEmpty);
  });

  test('a country payouts do not reach yet reads unavailable', () async {
    banks = {'country': 'gh', 'available': false, 'items': <Object>[]};
    final served = await build().banks();
    expect(served.country, 'GH');
    expect(served.available, isFalse);
    expect(served.banks, isEmpty);
  });

  test('a profile with no country reads none', () async {
    banks = {'country': '', 'available': false, 'items': <Object>[]};
    final served = await build().banks();
    expect(served.country, isNull);
    expect(served.available, isFalse);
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

    test('the 403 payouts_unavailable is final; any other refusal or no '
        'answer is a failure to retry, never a raw DioException', () async {
      for (final (reply, want) in <(StubReplyOf, EarningsErrorCode)>[
        (
          () => stubJson(403, {
            'error': {
              'code': 'forbidden',
              'message': "Payout details can't be added to this account.",
              'details': {'reason': 'payouts_unavailable'},
            },
          }),
          EarningsErrorCode.payoutsUnavailable,
        ),
        (
          () => stubJson(403, {
            'error': {
              'code': 'forbidden',
              'message': 'Enable a designer profile first',
              'details': {'reason': 'designer_required'},
            },
          }),
          EarningsErrorCode.bankResolutionFailed,
        ),
        (
          () => stubJson(500, {
            'error': {'code': 'internal', 'message': 'boom'},
          }),
          EarningsErrorCode.bankResolutionFailed,
        ),
      ]) {
        final refusing = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
          ..httpClientAdapter = StubAdapter((options, body) {
            if (options.method == 'POST') return reply();
            return stubJson(200, {'kyc_state': 'none'});
          });
        final api = EarningsRepositoryApi(
          dio: refusing,
          pollInterval: Duration.zero,
          pollAttempts: 1,
        );
        for (final call in <Future<Object?> Function()>[
          () => api.resolveBank('058', '0123456789'),
          () => api.attachPayoutAccount('058', '0123456789'),
        ]) {
          await expectLater(
            call(),
            throwsA(
              isA<EarningsException>().having((e) => e.code, 'code', want),
            ),
          );
        }
      }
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
      EarningsEntryKind.payout,
      EarningsEntryKind.payout,
      EarningsEntryKind.feeLine,
    ]);
    // A payout whose transfer died is failed, never held or sent.
    expect(earnings.transactions[3].failed, isTrue);
    expect(earnings.transactions[3].held, isFalse);
    expect(earnings.transactions[1].held, isTrue);
    // An accepted transfer is paid out and lands the next working day; only
    // one held for an OTP (state pending) is `held`.
    expect(earnings.transactions[2].sent, isTrue);
    expect(earnings.transactions[2].held, isFalse);
    expect(earnings.transactions[0].held, isFalse);
    expect(earnings.transactions[0].orderNumber, 'APR-1');
  });

  test('earnings read only the currency the server names', () async {
    final earnings = await build().earnings();
    expect(earnings.currency, 'NGN');
    // Each entry keeps the currency the server names for it.
    expect(earnings.transactions.map((t) => t.currency), [
      'NGN',
      'NGN',
      'NGN',
      'NGN',
      'NGN',
    ]);

    dio.httpClientAdapter = StubAdapter(
      (options, body) => stubJson(200, {
        'balance_cents': 0,
        'pending_cents': 0,
        'transactions': <Object>[],
      }),
    );
    expect((await build().earnings()).currency, isEmpty);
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

  test('connectDashboardLink posts for the Express dashboard link', () async {
    final uri = await build().connectDashboardLink();

    expect(uri, Uri.parse('https://connect.stripe.com/express/x'));
  });

  test('requestPayout is unsupported: payouts settle server-side', () {
    expect(build().canRequestPayout, isFalse);
    expect(() => build().requestPayout(), throwsUnsupportedError);
  });
}
