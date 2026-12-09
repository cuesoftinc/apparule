import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:material_ui/material_ui.dart';

/// R38: the quiet line on a scan result measured without a weight. Nothing
/// shows for a session that carries one, or for a manual entry.
class WeightAccuracyNote extends StatelessWidget {
  const WeightAccuracyNote({required this.session, super.key});

  final MeasurementSession session;

  @override
  Widget build(BuildContext context) {
    if (!session.weightMissing) return const SizedBox.shrink();
    return AppBanner(message: context.l10n.measureLessAccurate);
  }
}
