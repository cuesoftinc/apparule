import 'package:apparule/l10n/generated/app_localizations.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/orders/presentation/ship_failure_text.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

void main() {
  test('a label the carrier would not sell is named plainly', () {
    expect(
      shipFailureText(
        _en,
        const OrderException(OrderErrorCode.labelUnavailable),
      ),
      "We can't book delivery right now. We've been told and will sort it "
      'out; please try again later.',
    );
  });

  test('any other failure keeps the shared try-again copy', () {
    expect(
      shipFailureText(_en, const OrderException(OrderErrorCode.networkFailed)),
      isNull,
    );
    expect(shipFailureText(_en, StateError('x')), isNull);
  });
}
