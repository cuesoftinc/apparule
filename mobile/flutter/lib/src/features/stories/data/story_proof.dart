import 'dart:io';

import 'package:apparule/src/features/measurements/data/camera_service_files.dart';

/// Dev seam for phone pictures of every story state: the state to draw is the
/// word in `story-state.txt` in the app's proof folder, read on each call, so
/// one build shows all of them. Built only when the app is compiled with
/// `SAMPLE_STORIES=file`.
String storyProofState() {
  try {
    return File(
      '${CameraServiceFiles.defaultDirectory()}/story-state.txt',
    ).readAsStringSync().trim();
  } on Object {
    return '';
  }
}

/// The route the app opens on, from `story-route.txt` beside the state word
/// (`SAMPLE_STORIES=file` only), so a picture needs no taps to get there.
String? storyProofRoute() {
  if (const String.fromEnvironment('SAMPLE_STORIES') != 'file') return null;
  try {
    final route = File(
      '${CameraServiceFiles.defaultDirectory()}/story-route.txt',
    ).readAsStringSync().trim();
    return route.isEmpty ? null : route;
  } on Object {
    return null;
  }
}
