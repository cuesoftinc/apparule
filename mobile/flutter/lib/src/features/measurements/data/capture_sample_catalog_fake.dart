import 'package:apparule/src/features/measurements/data/capture_sample_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The §6 seed asset every scenario renders/captures.
const String captureSamplesAsset = 'assets/seed/dev/capture_samples.json';

/// Catalog for the capture screen's dev-flavor QC selector (the fake
/// repository loads its own copy lazily).
final FutureProvider<CaptureSampleCatalog> captureSampleCatalogProvider =
    FutureProvider<CaptureSampleCatalog>(
      (ref) => CaptureSampleCatalog.load(asset: captureSamplesAsset),
    );
