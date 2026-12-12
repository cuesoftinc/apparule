import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'capture_facing.g.dart';

/// Which lens the body-measurement capture opens on, kept for the app
/// session: the back lens first, so a friend can take the photos, and the
/// last lens the person flipped to after that.
@Riverpod(keepAlive: true)
class CaptureFacing extends _$CaptureFacing {
  @override
  CameraFacing build() => CameraFacing.back;

  // ignore: use_setters_to_change_properties, a Riverpod notifier changes through methods.
  void choose(CameraFacing facing) => state = facing;
}
