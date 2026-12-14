import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ad_cta.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/story_progress_bar.dart';
import 'package:apparule/src/core/ui/story_viewer_header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// StoryAdFrame — the Figma `Story Ad Frame` set (285:2637 iOS, Android):
/// a sponsored story. The ad media full bleed, the progress bar, the
/// sponsored header (advertiser and the Sponsored chip that opens Why am I
/// seeing this), a headline and the story call to action pill. The label
/// never hides (SI-6).
class StoryAdFrame extends StatelessWidget {
  const StoryAdFrame({
    required this.media,
    required this.advertiser,
    required this.advertiserImage,
    required this.ctaLabel,
    required this.onCta,
    required this.onClose,
    required this.onWhy,
    this.headline,
    this.segments = 5,
    this.current = 0,
    this.progress = 0,
    this.onMenu,
    this.platform,
    super.key,
  });

  final Widget media;
  final String advertiser;
  final ImageProvider<Object>? advertiserImage;
  final String? headline;
  final String ctaLabel;
  final VoidCallback? onCta;
  final VoidCallback onClose;
  final VoidCallback? onWhy;
  final VoidCallback? onMenu;
  final int segments;
  final int current;
  final double progress;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ColoredBox(
      color: colors.bgImmersive,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          media,
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 120,
            child: MediaOverlay(kind: MediaOverlayKind.fadeTop),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 260,
            child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s8,
              ),
              child: Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s8,
                    ),
                    child: StoryProgressBar(
                      count: segments,
                      current: current,
                      progress: progress,
                    ),
                  ),
                  StoryViewerHeader(
                    name: advertiser,
                    image: advertiserImage,
                    age: '',
                    sponsored: true,
                    onSponsored: onWhy,
                    onMenu: onMenu,
                    onClose: onClose,
                    platform: platform,
                  ),
                  const Spacer(),
                  if (headline != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        headline!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.appType.heading.copyWith(
                          color: colors.textOnMedia,
                        ),
                      ),
                    ),
                  const SizedBox(height: AppSpaceTokens.s12),
                  AdCta(
                    label: ctaLabel,
                    onPressed: onCta,
                    placement: AdCtaPlacement.story,
                  ),
                  const SizedBox(height: AppSpaceTokens.s16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
