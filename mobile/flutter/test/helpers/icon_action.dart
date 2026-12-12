import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:flutter_test/flutter_test.dart';

/// The round icon button named [label] (its accessibility name).
Finder iconAction(String label) => find.byWidgetPredicate(
  (widget) => widget is AppIconButton && widget.semanticLabel == label,
  description: 'icon button "$label"',
);
