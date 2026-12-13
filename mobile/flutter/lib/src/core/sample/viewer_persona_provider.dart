import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which persona the TEST_MODE phone shows. The dev entrypoints read the
/// `SAMPLE_VIEWER` define (`designer`) in `fakeRepositoryOverrides`, so the
/// designer-only screens (Create Reel, Go Live, Event Create, Ads Manager)
/// open on a device; the default is the shopper.
final viewerPersonaProvider = Provider<ViewerPersona>(
  (ref) => ViewerPersona.shopper,
);
