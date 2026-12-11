import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:material_ui/material_ui.dart';

/// F2-4: the line on a scan result that does not fit the typed height
/// (capture-qc.md §3). Nothing shows for a session the API did not flag, or
/// for a manual entry.
class HeightSuspectNote extends StatelessWidget {
  const HeightSuspectNote({required this.session, super.key});

  final MeasurementSession session;

  @override
  Widget build(BuildContext context) {
    if (!session.heightSuspect) return const SizedBox.shrink();
    return AppBanner(
      tone: BannerTone.warn,
      message: context.l10n.measureHeightSuspect,
    );
  }
}
