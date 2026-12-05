import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:material_ui/material_ui.dart';

/// The sheets the profile-safety area owns. Signatures are final; the body
/// is a plain Sheet until that area builds it.

/// Report Sheet over [subject] (D81 subjects and reasons).
Future<void> showReportSheet(BuildContext context, ReportSubject subject) =>
    Sheet.show<void>(
      context,
      title: 'Report',
      child: const SizedBox(height: 200),
    );

/// Block confirm for [username].
Future<void> showBlockSheet(BuildContext context, String username) =>
    Sheet.show<void>(
      context,
      title: 'Block',
      child: const SizedBox(height: 160),
    );
