import 'dart:async';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/brand_wordmark.dart';
import 'package:material_ui/material_ui.dart';

/// How long the silent restore may run before the boot frame admits a
/// progress affordance (no spinners
/// unless restore exceeds ~300ms — over fakes it resolves in
/// milliseconds, so the spinner is a slow-network Firebase contingency).
const Duration kBootSpinnerDelay = Duration(milliseconds: 300);

/// The native splash ground (flutter_native_splash.yaml): Mist in Light,
/// #1B2130 in Dark.
const Color kBootGroundLight = Color(0xFFEEF1F6);
const Color kBootGroundDark = Color(0xFF1B2130);

/// The in-app boot state — the frame between the native splash and the
/// router while the silent session restore runs (mobile-implementation.md
/// §9). A minimal branded surface: the
/// wordmark centered on the native splash ground, so cold start reads as
/// one continuous surface and a signed-out boot never flashes C1 chrome.
class BootScreen extends StatefulWidget {
  const BootScreen({super.key});

  @override
  State<BootScreen> createState() => _BootScreenState();
}

class _BootScreenState extends State<BootScreen> {
  Timer? _spinnerTimer;
  bool _showSpinner = false;

  @override
  void initState() {
    super.initState();
    _spinnerTimer = Timer(kBootSpinnerDelay, () {
      setState(() => _showSpinner = true);
    });
  }

  @override
  void dispose() {
    _spinnerTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final spacing = theme.extension<AppSpacing>()!;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark
          ? kBootGroundDark
          : kBootGroundLight,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // The Story wordmark (design.md §2) — brand continuity from
            // splash to sign-in.
            const BrandWordmark(height: 44),
            SizedBox(height: spacing.s8),
            // Reserved slot: the wordmark must not shift when the spinner
            // arrives.
            SizedBox.square(
              dimension: 20,
              child: _showSpinner
                  ? CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.text2,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
