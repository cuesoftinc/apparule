import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/earnings/domain/earnings.dart';
import 'package:apparule/src/features/earnings/domain/earnings_exception.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:dio/dio.dart';

/// The real designer-money repository over the API:
///
///   `POST /designer-profile` · `GET /designer/earnings` ·
///   `GET|POST /designer/payout-account` · `POST /designer/payout-account/resolve` ·
///   `POST /designer/payout-account/connect`
///
/// The viewer's designer state and names come from `GET /me`. Verification is
/// asynchronous server-side (the account reads `pending` until commerce
/// resolves it with Paystack), so resolveBank and attachPayoutAccount
/// poll the account a few times. The bank list is the payment provider's for
/// the designer's own profile country (`GET /designer/banks`, which says
/// where payouts can be added today), and the API checks a submitted bank
/// against that same list. [requestPayout] has no route (payouts settle
/// server-side).
class EarningsRepositoryApi implements EarningsRepository {
  EarningsRepositoryApi({
    required this._dio,
    this.pollInterval = const Duration(milliseconds: 600),
    this.pollAttempts = 5,
  });

  static const String _mePath = '/api/v1/me';
  static const String _profilePath = '/api/v1/designer-profile';
  static const String _earningsPath = '/api/v1/designer/earnings';
  static const String _payoutPath = '/api/v1/designer/payout-account';
  static const String _banksPath = '/api/v1/designer/banks';

  final Dio _dio;
  final Duration pollInterval;
  final int pollAttempts;

  @override
  Future<DesignerStatus> status() async {
    final me = (await _dio.get<Map<String, dynamic>>(_mePath)).data!;
    final designer = me['designer'] as Map<String, dynamic>?;
    final payoutsAvailable = designer?['payouts_available'] != false;
    if (designer == null || designer['enabled'] != true) {
      return DesignerStatus(payoutsAvailable: payoutsAvailable);
    }
    final account = await _payoutAccount();
    return DesignerStatus(
      enabled: true,
      username: me['username'] as String?,
      displayName: me['display_name'] as String?,
      payoutAccount: account,
      payoutsAvailable: payoutsAvailable,
      pausedAt: switch (designer['paused_at']) {
        final String at => DateTime.parse(at),
        _ => null,
      },
    );
  }

  Future<PayoutAccount?> _payoutAccount() async {
    final json = (await _dio.get<Map<String, dynamic>>(_payoutPath)).data!;
    return _account(json);
  }

  static PayoutAccount? _account(Map<String, dynamic> json) {
    final state = json['kyc_state'] as String? ?? 'none';
    final bankName = json['bank_name'] as String?;
    if (state == 'none' || bankName == null) return null;
    return PayoutAccount(
      providerRef: json['provider_ref'] as String? ?? '',
      bankCode: json['bank_code'] as String? ?? '',
      bankName: bankName,
      accountLast4: json['account_last4'] as String? ?? '',
      accountName: json['account_name'] as String? ?? '',
      kycState: switch (state) {
        'verified' => KycState.verified,
        'lapsed' => KycState.lapsed,
        _ => KycState.pending,
      },
    );
  }

  @override
  Future<DesignerStatus> enableDesigner({
    required String username,
    required String displayName,
    String? bio,
  }) async {
    if (displayName.trim().isEmpty) {
      throw const EarningsException(
        EarningsErrorCode.validationFailed,
        'display_name is required',
      );
    }
    // The API keeps the account's own username; only the name and bio are
    // the profile's to set.
    await _dio.post<Map<String, dynamic>>(
      _profilePath,
      data: <String, Object?>{
        'display_name': displayName.trim(),
        'bio': bio ?? '',
      },
    );
    return status();
  }

  @override
  Future<PayoutBanks> banks() async {
    final response = await _dio.get<Map<String, dynamic>>(_banksPath);
    final json = response.data ?? <String, dynamic>{};
    final country = (json['country'] as String? ?? '').trim().toUpperCase();
    return PayoutBanks(
      country: country.isEmpty ? null : country,
      available: json['available'] == true,
      route: switch (json['route']) {
        'stripe' => PayoutRoute.stripe,
        'none' => PayoutRoute.none,
        _ => PayoutRoute.paystack,
      },
      banks: <BankOption>[
        for (final bank
            in (json['items'] as List<dynamic>? ?? <dynamic>[])
                .whereType<Map<String, dynamic>>())
          if ((bank['code'], bank['name']) case (
            final String code,
            final String name,
          ))
            BankOption(code: code, name: name),
      ],
    );
  }

  @override
  Future<ConnectStatus> connectStatus() async {
    final json = (await _dio.get<Map<String, dynamic>>(_payoutPath)).data!;
    final connect = json['connect'];
    if (connect is! Map<String, dynamic>) {
      return const ConnectStatus(state: ConnectState.none);
    }
    return ConnectStatus(
      state: switch (connect['state']) {
        'pending' => ConnectState.pending,
        'needs_info' => ConnectState.needsInfo,
        'active' => ConnectState.active,
        _ => ConnectState.none,
      },
      due: <String>[
        for (final item in connect['due'] as List<dynamic>? ?? <dynamic>[])
          if (item is String) item,
      ],
    );
  }

  @override
  Future<Uri> startConnectOnboarding() async {
    final json = (await _dio.post<Map<String, dynamic>>(
      '$_payoutPath/connect',
      data: <String, Object?>{},
    )).data!;
    return Uri.parse(json['url'] as String);
  }

  @override
  Future<Uri> connectDashboardLink() async {
    final json = (await _dio.post<Map<String, dynamic>>(
      '$_payoutPath/connect/dashboard',
      data: <String, Object?>{},
    )).data!;
    return Uri.parse(json['url'] as String);
  }

  /// Polls the payout account until it leaves `pending` or carries a
  /// refusal reason.
  Future<Map<String, dynamic>> _settled() async {
    var json = <String, dynamic>{};
    for (var attempt = 0; attempt < pollAttempts; attempt++) {
      json = (await _dio.get<Map<String, dynamic>>(_payoutPath)).data!;
      final pending = json['kyc_state'] == 'pending';
      final refused = json['reason'] != null;
      if (!pending || refused || json['account_name'] != null) return json;
      await Future<void>.delayed(pollInterval);
    }
    return json;
  }

  @override
  Future<BankResolution> resolveBank(
    String bankCode,
    String accountNumber,
  ) async {
    if (bankCode.isEmpty || accountNumber.isEmpty) {
      throw const EarningsException(EarningsErrorCode.validationFailed);
    }
    final json = await _payoutCall(() async {
      await _dio.post<Map<String, dynamic>>(
        '$_payoutPath/resolve',
        data: <String, Object?>{
          'bank_code': bankCode,
          'account_number': accountNumber,
        },
      );
      return _settled();
    });
    final name = json['account_name'] as String?;
    if (json['reason'] != null || name == null) {
      throw EarningsException(
        EarningsErrorCode.bankResolutionFailed,
        json['reason'] as String?,
      );
    }
    return BankResolution(
      accountName: name,
      bankCode: bankCode,
      accountNumber: accountNumber,
    );
  }

  @override
  Future<DesignerStatus> attachPayoutAccount(
    String bankCode,
    String accountNumber,
  ) => _payoutCall(() async {
    await _dio.post<Map<String, dynamic>>(
      _payoutPath,
      data: <String, Object?>{
        'bank_code': bankCode,
        'account_number': accountNumber,
      },
    );
    return status();
  });

  /// Runs a payout-form call and turns every API failure into the form's
  /// own: a 403 naming `payouts_unavailable` is final, anything else (a
  /// refusal, a server error, no answer) is a failure the designer can
  /// retry. Nothing leaves as a raw [DioException], so the form always
  /// settles.
  static Future<T> _payoutCall<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on DioException catch (error) {
      final body = error.response?.data;
      final details = body is Map && body['error'] is Map
          ? (body['error'] as Map)['details']
          : null;
      final reason = details is Map ? details['reason'] : null;
      if (error.response?.statusCode == 403 &&
          reason == 'payouts_unavailable') {
        throw const EarningsException(
          EarningsErrorCode.payoutsUnavailable,
          'payouts_unavailable',
        );
      }
      throw EarningsException(
        EarningsErrorCode.bankResolutionFailed,
        'HTTP ${error.response?.statusCode ?? 'no answer'}',
      );
    }
  }

  @override
  Future<Earnings> earnings() async {
    final Map<String, dynamic> json;
    try {
      json = (await _dio.get<Map<String, dynamic>>(_earningsPath)).data!;
    } on DioException catch (error) {
      if (error.response?.statusCode == 403) {
        throw const EarningsException(
          EarningsErrorCode.designerProfileRequired,
        );
      }
      rethrow;
    }
    return Earnings(
      availableCents: (json['balance_cents'] as num).toInt(),
      pendingCents: (json['pending_cents'] as num).toInt(),
      frozenCents: (json['frozen_cents'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? '',
      transactions: <EarningsEntry>[
        for (final entry
            in (json['transactions'] as List<dynamic>? ?? <dynamic>[])
                .cast<Map<String, dynamic>>())
          EarningsEntry(
            id: entry['id'] as String,
            kind: switch (entry['kind'] as String) {
              'payout' => EarningsEntryKind.payout,
              'escrow_held' => EarningsEntryKind.escrowHeld,
              'escrow_frozen' => EarningsEntryKind.escrowFrozen,
              'refund' => EarningsEntryKind.refund,
              _ => EarningsEntryKind.feeLine,
            },
            amountCents: (entry['amount_cents'] as num).toInt(),
            currency: entry['currency'] as String? ?? '',
            orderNumber: entry['order_number'] as String?,
            providerRef: entry['provider_ref'] as String?,
            createdAt: DateTime.parse(entry['created_at'] as String),
            // A payout held for an OTP is not sent: the row reads Processing.
            held:
                entry['kind'] == 'escrow_held' ||
                entry['kind'] == 'escrow_frozen' ||
                (entry['kind'] == 'payout' && entry['state'] == 'pending'),
            // An accepted transfer is paid out and lands the next working day.
            sent: entry['kind'] == 'payout' && entry['state'] == 'sent',
            failed: entry['kind'] == 'payout' && entry['state'] == 'failed',
            releaseAt: switch (entry['release_at']) {
              final String at => DateTime.parse(at),
              _ => null,
            },
          ),
      ],
    );
  }

  @override
  bool get canRequestPayout => false;

  @override
  Future<Earnings> requestPayout() => throw UnsupportedError(
    'The API settles payouts on its own; there is no early-payout route',
  );
}
