import 'package:apparule/src/core/utils/formats.dart';

/// 172.7 → `5 ft 8 in`; the cm display is `172.7 cm`.
String formatHeight(double cm, [MeasureUnit unit = MeasureUnit.inch]) {
  if (unit == MeasureUnit.cm) return formatCm(cm, unit);
  final totalInches = (cm / cmPerInch).round();
  return '${totalInches ~/ 12} ft ${totalInches % 12} in';
}
