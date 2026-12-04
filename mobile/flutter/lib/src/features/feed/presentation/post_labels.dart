import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/feed/domain/post.dart';

/// The price line of a look: its base price, or "On request".
String postPriceLabel(AppLocalizations l10n, Post post) =>
    post.basePriceCents == null
    ? l10n.feedPriceOnRequest
    : formatNaira(post.basePriceCents!, currency: post.currency);
