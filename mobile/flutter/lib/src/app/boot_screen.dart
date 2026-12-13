import 'dart:async';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/progress.dart';
import 'package:apparule/src/core/ui/splash_mark.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:material_ui/material_ui.dart';

/// How long the silent restore may run before the boot frame admits a
/// progress affordance (no spinners
/// unless restore exceeds ~300ms — over fakes it resolves in
/// milliseconds, so the spinner is a slow-network Firebase contingency).
const Duration kBootSpinnerDelay = Duration(milliseconds: 300);

/// The splash mark's size (Figma Splash 234:970: the standalone mark at
/// 112 px, centred).
const double kBootMarkSize = 112;

const double _kSpinnerSlot = 20;

/// The in-app boot state, the frame between the native splash and the
/// router while the silent session restore runs (mobile-implementation.md
/// §9). It is the Splash of the first-run design (C36, C44): the standalone
/// mark centred on bg/ground, animating in over 720 ms (see [SplashMark]) and
/// then holding until the app is ready. The native launch screen is the bare
/// Mist or #1B2130 ground (flutter_native_splash.yaml), the first animation
/// frame, so the hand-over shows no flash and a signed-out boot never flashes
/// C1 chrome.
class BootScreen extends StatefulWidget {
  const BootScreen({
    this.restoring = true,
    this.unreachable = false,
    super.key,
  });

  /// False once the session restore has landed and the splash is only
  /// finishing its animation: the spinner is never admitted then.
  final bool restoring;

  /// The server's capabilities report could not be read and no answer is
  /// kept from an earlier run: the retry state in place of the mark.
  final bool unreachable;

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
      if (mounted) setState(() => _showSpinner = true);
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
    if (widget.unreachable) {
      return Scaffold(
        backgroundColor: colors.bgGround,
        body: const SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppLayoutTokens.pageMargin,
                ),
                child: CapabilityRetryMessage(),
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: colors.bgGround,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // Mirrors the spinner slot below so the mark sits exactly at
            // the centre of the screen.
            const SizedBox(height: AppSpaceTokens.s2 + _kSpinnerSlot),
            // The Story mark (design.md §2), fading in from the bare ground.
            const SplashMark(size: kBootMarkSize),
            const SizedBox(height: AppSpaceTokens.s2),
            // Reserved slot: the mark must not shift when the spinner
            // arrives.
            SizedBox.square(
              dimension: _kSpinnerSlot,
              child: _showSpinner && widget.restoring
                  ? AppSpinner(
                      size: _kSpinnerSlot,
                      strokeWidth: 2,
                      color: colors.textSecondary,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
