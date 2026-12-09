import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/support_link.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The Figma `Under Review` screen (449:9892): an own item held back for a
/// person to check, with the banner, the item, the step track and what
/// happens next; Loading (697:87050), Error (697:87115) and No Access
/// (697:87180) are its other pages. No Access is what the engine answers for
/// an item that is not the viewer's.
class UnderReviewScreen extends ConsumerStatefulWidget {
  const UnderReviewScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<UnderReviewScreen> createState() => _UnderReviewScreenState();
}

enum _Page { loading, ready, failed, noAccess }

class _UnderReviewScreenState extends ConsumerState<UnderReviewScreen> {
  _Page _page = _Page.loading;
  late ReviewItem _item;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _page = _Page.loading);
    try {
      final item = await ref
          .read(safetyRepositoryProvider)
          .reviewItem(widget.id);
      if (!mounted) return;
      setState(() {
        _item = item;
        _page = _Page.ready;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _page = isNoAccess(error) ? _Page.noAccess : _Page.failed);
    }
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      const ProfileRoute().go(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final withActions = _page == _Page.ready || _page == _Page.loading;
    return AppScreen(
      title: l10n.safetyReviewTitle,
      onBack: _leave,
      backLabel: l10n.safetyReviewBack,
      actions: <Widget>[
        if (withActions) ...<Widget>[
          Button(
            label: l10n.safetyReviewProfile,
            expand: true,
            onPressed: _page == _Page.ready ? _leave : null,
          ),
          Button(
            label: l10n.safetyReviewGuidelines,
            kind: ButtonKind.ghost,
            expand: true,
            onPressed: () => unawaited(
              launchUrl(
                Uri.parse(kTermsUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ),
        ],
      ],
      body: switch (_page) {
        _Page.loading => const _Skeletons(),
        _Page.ready => ListView(
          padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
          children: <Widget>[_Ready(item: _item)],
        ),
        _Page.failed => Center(
          child: StateMessage(
            kind: StateMessageKind.error,
            icon: AppIcons.alertCircle,
            title: l10n.safetyReviewErrorTitle,
            body: l10n.safetyReviewErrorBody,
            actionLabel: l10n.safetyReviewRetry,
            onAction: () => unawaited(_load()),
          ),
        ),
        _Page.noAccess => Center(
          child: StateMessage(
            kind: StateMessageKind.empty,
            icon: AppIcons.lock,
            title: l10n.safetyReviewNoAccessTitle,
            body: l10n.safetyReviewNoAccessBody,
            actionLabel: l10n.safetyReviewProfile,
            onAction: _leave,
          ),
        ),
      },
    );
  }
}

class _Skeletons extends StatelessWidget {
  const _Skeletons();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(AppSpaceTokens.s16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s16,
      children: <Widget>[
        Skeleton.block(width: 320, height: 44, radius: 8),
        Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Skeleton.block(width: 56, height: 56, radius: 8),
            Skeleton.block(width: 220, height: 14, radius: 6),
          ],
        ),
        Skeleton.block(width: 340, height: 3, radius: 2),
        Skeleton.block(width: 150, height: 12, radius: 6),
      ],
    ),
  );
}

class _Ready extends ConsumerWidget {
  const _Ready({required this.item});

  final ReviewItem item;

  String _when(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final now = ref.watch(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final posted = DateTime(
      item.postedAt.year,
      item.postedAt.month,
      item.postedAt.day,
    );
    if (!posted.isBefore(today)) return l10n.safetyReviewWhenToday;
    final date = DateFormat.MMMd(
      Localizations.localeOf(context).toString(),
    ).format(posted);
    return l10n.safetyReviewWhenEarlier(date);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final image = seedMediaImageOrNull(item.imageUrl);
    final fallback = item.story
        ? l10n.safetyReviewItemStory
        : l10n.safetyReviewItemPost;
    final title = item.title.isEmpty ? fallback : item.title;
    Widget next(IconData icon, String text) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        Icon(icon, size: 20, color: colors.textPrimary),
        Expanded(
          child: Text(
            text,
            style: type.body.copyWith(color: colors.textSecondary),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppBannerRow(
          title: item.story
              ? l10n.safetyReviewBannerStory
              : l10n.safetyReviewBannerPost,
          message: l10n.safetyReviewBannerBody,
          icon: AppIcons.alertCircle,
          tone: BannerTone.warn,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s8,
            AppSpaceTokens.s16,
            0,
          ),
          child: Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(context.appRadii.md),
                child: SizedBox.square(
                  dimension: 56,
                  child: image == null
                      ? ColoredBox(color: colors.bgRaised)
                      : Image(
                          image: image,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                        ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      _when(context, ref),
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s12,
            AppSpaceTokens.s16,
            0,
          ),
          child: AppStepIndicator(
            step: item.step,
            steps: item.steps,
            label: l10n.safetyReviewStep(item.step, item.steps),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpaceTokens.s16,
            AppSpaceTokens.s24,
            AppSpaceTokens.s16,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s16,
            children: <Widget>[
              Semantics(
                header: true,
                child: Text(
                  l10n.safetyReviewNext,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
              ),
              next(AppIcons.eye, l10n.safetyReviewNextCheck),
              next(AppIcons.bell, l10n.safetyReviewNextNotify),
              next(AppIcons.flag, l10n.safetyReviewNextAppeal),
            ],
          ),
        ),
      ],
    );
  }
}
