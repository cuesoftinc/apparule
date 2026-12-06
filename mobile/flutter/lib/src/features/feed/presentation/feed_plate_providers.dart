import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'feed_plate_providers.g.dart';

/// The city under a designer's name on a feed look (Figma `Designer Row`);
/// `null` when the profile has no locality.
@riverpod
Future<String?> designerLocality(Ref ref, String username) async {
  final profile = await ref
      .watch(postRepositoryProvider)
      .publicProfile(username);
  return profile.locality;
}

/// The Fit Badge detail ("Bust 36.5 in · Shoulder 15.0 in") read off the
/// viewer's own vault; `null` when the vault holds no bust, chest or
/// shoulder yet, so the badge is left off rather than invented.
@riverpod
Future<String?> feedFitDetail(Ref ref) async {
  final sessions = await ref
      .watch(measurementRepositoryProvider)
      .vaultSessions();
  final latest = latestMeasurements(sessions);
  String? read(List<String> names) {
    for (final name in names) {
      for (final measurement in latest) {
        if (measurement.name == name) {
          return '${humanizeMeasureName(name)} '
              '${formatCm(measurement.valueCm)}';
        }
      }
    }
    return null;
  }

  final parts = <String>[
    ?read(const <String>['bust', 'chest']),
    ?read(const <String>['shoulder']),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
