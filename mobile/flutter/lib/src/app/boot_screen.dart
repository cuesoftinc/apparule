import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/splash_mark.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:material_ui/material_ui.dart';

/// The splash mark's size (Figma Splash 234:970: the standalone mark at
/// 112 px, centred).
const double kBootMarkSize = 112;

/// The in-app boot state, the frame between the native splash and the
/// router while the silent session restore runs (mobile-implementation.md
/// §9). It is the Splash of the first-run design (C36, C44): the standalone
/// mark centred on bg/ground, animating in over 720 ms (see [SplashMark]) and
/// then holding until the app is ready. The native launch screen is the bare
/// Mist or #1B2130 ground (flutter_native_splash.yaml), the first animation
/// frame, so the hand-over shows no flash and a signed-out boot never flashes
/// C1 chrome.
class BootScreen extends StatefulWidget {
  const BootScreen({this.unreachable = false, super.key});

  /// The server's capabilities report could not be read and no answer is
  /// kept from an earlier run: the retry state in place of the mark.
  final bool unreachable;

  @override
  State<BootScreen> createState() => _BootScreenState();
}

class _BootScreenState extends State<BootScreen> {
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
    // The logo alone on its ground, never a spinner.
    return Scaffold(
      backgroundColor: colors.bgGround,
      body: const Center(child: SplashMark(size: kBootMarkSize)),
    );
  }
}
