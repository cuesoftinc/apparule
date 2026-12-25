import 'package:apparule/l10n/generated/app_localizations.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';

/// What a designer is told when marking an order shipped failed for a reason
/// worth naming: a label the carrier would not sell is ours to sort out, so it
/// says so plainly. `null` leaves the shared "try again" copy.
String? shipFailureText(AppLocalizations l10n, Object error) =>
    error is OrderException && error.code == OrderErrorCode.labelUnavailable
    ? l10n.labelUnavailableToast
    : null;
