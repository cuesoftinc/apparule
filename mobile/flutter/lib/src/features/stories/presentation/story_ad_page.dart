import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'dart:async';

import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/story_ad_frame.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/ad_sheets.dart';
import 'package:apparule/src/features/ads/presentation/ad_tracking.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The sponsored story group: one ad full screen in the story viewer, the
/// Sponsored chip from the first frame (it opens Why You See This Ad), the
/// headline and the call to action. It counts an impression after one second
/// and moves on after [length]. Loading and Error draw the same frame.
class StoryAdPage extends ConsumerStatefulWidget {
  const StoryAdPage({
    required this.ad,
    required this.active,
    required this.onClose,
    required this.onNext,
    this.length = const Duration(seconds: 6),
    super.key,
  });

  final ServedAd ad;
  final bool active;
  final VoidCallback onClose;
  final VoidCallback onNext;
  final Duration length;

  @override
  ConsumerState<StoryAdPage> createState() => _StoryAdPageState();
}

class _StoryAdPageState extends ConsumerState<StoryAdPage>
    with SingleTickerProviderStateMixin {
  // A story's clock, not a decoration: Reduce Motion keeps its length.
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: widget.length,
    animationBehavior: AnimationBehavior.preserve,
  );
  Timer? _impression;
  bool _counted = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _progress.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && widget.active) {
        widget.onNext();
      }
    });
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(StoryAdPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _start();
    if (!widget.active && old.active) {
      _impression?.cancel();
      _progress.stop();
    }
  }

  @override
  void dispose() {
    _impression?.cancel();
    _progress.dispose();
    super.dispose();
  }

  void _start() {
    _impression = Timer(const Duration(seconds: 1), () {
      if (_counted || !mounted) return;
      _counted = true;
      unawaited(
        ref
            .read(adsRepositoryProvider)
            .event(widget.ad.serveId, click: false)
            .onError<Object>((_, _) {}),
      );
    });
    unawaited(_progress.forward(from: 0));
  }

  void _hidden() {
    ref.read(hiddenStoryAdsProvider.notifier).hide(widget.ad.serveId);
    widget.onNext();
  }

  void _cta() {
    final ad = widget.ad;
    reportAdClick(ref, ad.serveId);
    unawaited(
      PublicProfileRoute(username: ad.advertiserUsername).push<void>(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ad = widget.ad;
    final url = ad.mediaUrl;
    if (_failed || url == null) {
      return _Problem(onClose: widget.onClose);
    }
    return AnimatedBuilder(
      animation: _progress,
      builder: (context, _) => StoryAdFrame(
        media: Image(
          image: seedMediaImage(url),
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          loadingBuilder: (context, child, event) => event == null
              ? child
              : const ColoredBox(color: AppFixedColors.mediaBlack),
          errorBuilder: (context, error, stack) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _failed = true);
            });
            return const ColoredBox(color: AppFixedColors.mediaBlack);
          },
        ),
        advertiser: ad.advertiser,
        advertiserImage: seedMediaImageOrNull(ad.advertiserAvatar),
        headline: ad.headline,
        ctaLabel: adCtaLabel(ad.cta),
        onCta: _cta,
        onClose: widget.onClose,
        segments: 1,
        progress: _progress.value,
        onWhy: () => unawaited(
          showAdWhy(
            context,
            serveId: ad.serveId,
            ad: ad,
            onHidden: _hidden,
          ),
        ),
        onMenu: () => unawaited(
          showAdMenu(
            context,
            serveId: ad.serveId,
            ad: ad,
            onHidden: _hidden,
          ),
        ),
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return ColoredBox(
      color: colors.bgImmersive,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Could not load this ad',
              style: type.title.copyWith(color: colors.textOnMedia),
            ),
            const SizedBox(height: AppSpaceTokens.s16),
            Button(
              label: context.l10n.chatPhotoViewerClose,
              kind: ButtonKind.secondary,
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}
