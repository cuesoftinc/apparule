import 'package:apparule/src/core/ui/sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Boost Sheet (Figma 539:39231), owned by the ads area: boost the post
/// [postId] from the own post menu. Final signature, plain Sheet body until
/// the area builds it.
Future<void> showBoostSheet(BuildContext context, {required String postId}) =>
    Sheet.show<void>(
      context,
      title: 'Boost',
      child: const SizedBox(height: 200),
    );
