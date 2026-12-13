import 'package:material_ui/material_ui.dart';

/// The Figma `Platform` axis: iOS and Android frames differ (A1), so every
/// component that has both drawings resolves one of these.
enum AppPlatform {
  ios,
  android;

  /// The drawing to use: [override] when given, else the theme platform
  /// (iOS and macOS draw iOS; everything else draws Android).
  static AppPlatform resolve(BuildContext context, [AppPlatform? override]) {
    if (override != null) return override;
    return switch (Theme.of(context).platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => AppPlatform.ios,
      _ => AppPlatform.android,
    };
  }

  bool get isIos => this == AppPlatform.ios;
}
