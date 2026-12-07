import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Your Body's ViewModel: the body built from the newest saved scan, or null
/// before the first scan. Read-only; a retake goes through the capture flow.
final FutureProvider<BodyProfile?> yourBodyViewModelProvider =
    FutureProvider.autoDispose<BodyProfile?>(
      (ref) => ref.watch(bodyRepositoryProvider).currentBody(),
    );
