import 'package:material_ui/material_ui.dart';

/// [base] with the bottom system inset (home indicator, gesture bar) added,
/// for a scroller that runs to the bottom edge of the screen: its last row
/// stops clear of the inset while the list still scrolls behind it. Inside a
/// pinned-actions page the inset is already consumed and nothing is added.
EdgeInsets appScrollPadding(BuildContext context, EdgeInsets base) =>
    base.copyWith(bottom: base.bottom + MediaQuery.paddingOf(context).bottom);
