import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/sponsored_chip.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Ad Menu (Figma 520:51464): Why Am I Seeing This, Hide This Ad and Report
/// Ad on a sponsored post or story. [serveId] is the single-use id the
/// engine issued with the card; [ad] carries the advertiser for the Why
/// screen; [onHidden] runs once the ad is hidden so the card leaves the list.
Future<void> showAdMenu(
  BuildContext context, {
  required String serveId,
  ServedAd? ad,
  VoidCallback? onHidden,
}) async {
  final choice = await Sheet.show<_AdChoice>(
    context,
    title: context.l10n.copy041,
    child: const _AdMenu(),
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case _AdChoice.why:
      await showAdWhy(context, serveId: serveId, ad: ad, onHidden: onHidden);
    case _AdChoice.hide:
      await _hide(context, serveId, onHidden);
    case _AdChoice.report:
      await showAdReport(context, serveId: serveId);
  }
}

enum _AdChoice { why, hide, report }

class _AdMenu extends StatelessWidget {
  const _AdMenu();

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      MenuItem(
        icon: AppIcons.megaphone,
        label: context.l10n.copy042,
        onPressed: () => Navigator.of(context).pop(_AdChoice.why),
      ),
      MenuItem(
        icon: AppIcons.close,
        label: context.l10n.copy043,
        onPressed: () => Navigator.of(context).pop(_AdChoice.hide),
      ),
      MenuItem(
        icon: AppIcons.flag,
        label: context.l10n.reportSheetTitleAd,
        kind: MenuItemKind.destructive,
        onPressed: () => Navigator.of(context).pop(_AdChoice.report),
      ),
    ],
  );
}

Future<void> _hide(
  BuildContext context,
  String serveId,
  VoidCallback? onHidden,
) async {
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  try {
    await container.read(adsRepositoryProvider).hide(serveId);
    onHidden?.call();
    showAppToastOn(
      messenger,
      l10n.adsHidden,
      kind: ToastKind.success,
    );
  } on Object {
    showAppToastOn(
      messenger,
      l10n.adsHideFailed,
      kind: ToastKind.error,
    );
  }
}

/// The report reasons for an ad, as the engine names them.
List<(String, String)> _reportReasons(AppLocalizations l10n) =>
    <(String, String)>[
      ('misleading_ad', l10n.adsReportMisleading),
      ('scam', l10n.adsReportScam),
      ('inappropriate', l10n.adsReportInappropriate),
      ('spam', l10n.adsReportSpam),
      ('minor_safety', l10n.reportReasonChildSafety),
      ('other', l10n.reportReasonSomethingElse),
    ];

/// Report Ad: the reasons in a sheet; one tap files the report.
Future<void> showAdReport(
  BuildContext context, {
  required String serveId,
}) async {
  final reason = await Sheet.show<String>(
    context,
    title: context.l10n.reportSheetTitleAd,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final (code, label) in _reportReasons(context.l10n))
          Builder(
            builder: (sheet) => MenuItem(
              icon: AppIcons.flag,
              label: label,
              onPressed: () => Navigator.of(sheet).pop(code),
            ),
          ),
      ],
    ),
  );
  if (!context.mounted || reason == null) return;
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  try {
    await container
        .read(adsRepositoryProvider)
        .reportAd(serveId, reason: reason);
    showAppToastOn(
      messenger,
      l10n.adsReportThanks,
      kind: ToastKind.success,
    );
  } on Object {
    showAppToastOn(
      messenger,
      l10n.adsReportFailed,
      kind: ToastKind.error,
    );
  }
}

/// Ad Why (Figma 314:1652): who the advertiser is, the plain reasons this ad
/// was picked for the viewer, the two controls, Hide This Ad and Report Ad.
/// A full screen on phones and a card from medium windows up.
Future<void> showAdWhy(
  BuildContext context, {
  required String serveId,
  ServedAd? ad,
  VoidCallback? onHidden,
}) {
  if (context.windowClass.isCompact) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            AdWhyScreen(serveId: serveId, ad: ad, onHidden: onHidden),
      ),
    );
  }
  return Sheet.show<void>(
    context,
    title: context.l10n.copy044,
    child: Builder(
      builder: (sheet) => AdWhyBody(
        serveId: serveId,
        ad: ad,
        onHidden: onHidden,
        close: () => Navigator.of(sheet).pop(),
      ),
    ),
  );
}

/// The Ad Why screen the phone pushes.
class AdWhyScreen extends StatelessWidget {
  const AdWhyScreen({required this.serveId, this.ad, this.onHidden, super.key});

  final String serveId;
  final ServedAd? ad;
  final VoidCallback? onHidden;

  @override
  Widget build(BuildContext context) => AppScreen(
    title: context.l10n.copy044,
    onBack: () => Navigator.of(context).pop(),
    backLabel: context.l10n.screenBackLabel,
    body: SingleChildScrollView(
      child: AdWhyBody(
        serveId: serveId,
        ad: ad,
        onHidden: onHidden,
        close: () => Navigator.of(context).pop(),
      ),
    ),
  );
}

/// The Why content: loading, the reasons, or an error with Retry.
class AdWhyBody extends ConsumerStatefulWidget {
  const AdWhyBody({
    required this.serveId,
    required this.close,
    this.ad,
    this.onHidden,
    super.key,
  });

  final String serveId;
  final ServedAd? ad;
  final VoidCallback? onHidden;
  final VoidCallback close;

  @override
  ConsumerState<AdWhyBody> createState() => _AdWhyBodyState();
}

class _AdWhyBodyState extends ConsumerState<AdWhyBody> {
  late Future<List<String>> _reasons;
  late Future<AdControls> _controls;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final repo = ref.read(adsRepositoryProvider);
    _reasons = repo.why(widget.serveId);
    _controls = repo.controls();
  }

  Future<void> _set({bool? follows, bool? location}) async {
    final repo = ref.read(adsRepositoryProvider);
    setState(() {
      _controls = repo.setControls(useFollows: follows, useLocation: location);
    });
  }

  IconData _icon(String reason) {
    final r = reason.toLowerCase();
    if (r.contains('follow')) return AppIcons.users;
    // l10n-ok
    if (r.contains('you are in') || r.contains('region')) {
      return AppIcons.mapPin;
    }
    if (r.contains('like')) return AppIcons.heart;
    return AppIcons.eye;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final ad = widget.ad;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (ad != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: Row(
                children: <Widget>[
                  Avatar(
                    name: ad.advertiser,
                    image: seedMediaImageOrNull(ad.advertiserAvatar),
                  ),
                  const SizedBox(width: AppSpaceTokens.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          ad.advertiser,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: type.label.copyWith(color: colors.textPrimary),
                        ),
                        if (ref
                                .watch(
                                  adAdvertiserLineProvider(
                                    ad.advertiserUsername,
                                  ),
                                )
                                .value
                            case final facts?
                            when adAdvertiserLineText(
                              context.l10n,
                              facts,
                            ).isNotEmpty)
                          Text(
                            adAdvertiserLineText(context.l10n, facts),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SponsoredChip(),
                ],
              ),
            ),
          const SizedBox(height: AppSpaceTokens.s16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
            child: Text(
              context.l10n.adsWhyHeading,
              style: type.label.copyWith(color: colors.textPrimary),
            ),
          ),
          FutureBuilder<List<String>>(
            future: _reasons,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(AppSpaceTokens.s16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        context.l10n.adsWhyLoadFailed,
                        style: type.body.copyWith(color: colors.textSecondary),
                      ),
                      const SizedBox(height: AppSpaceTokens.s8),
                      Button(
                        label: context.l10n.vaultRetry,
                        kind: ButtonKind.secondary,
                        onPressed: () => setState(_load),
                      ),
                    ],
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(AppSpaceTokens.s16),
                  child: AppBone(height: 80),
                );
              }
              return Column(
                children: <Widget>[
                  for (final reason in snapshot.data!)
                    _ReasonRow(icon: _icon(reason), text: reason),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpaceTokens.s16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
            child: Text(
              context.l10n.adsControlsHeading,
              style: type.label.copyWith(color: colors.textPrimary),
            ),
          ),
          FutureBuilder<AdControls>(
            future: _controls,
            builder: (context, snapshot) {
              final controls = snapshot.data;
              return Column(
                children: <Widget>[
                  _ControlRow(
                    icon: AppIcons.users,
                    title: context.l10n.copy045,
                    detail: context.l10n.copy046,
                    value: controls?.useFollows ?? true,
                    onChanged: controls == null
                        ? null
                        : (v) => _set(follows: v),
                  ),
                  _ControlRow(
                    icon: AppIcons.mapPin,
                    title: context.l10n.copy047,
                    detail: context.l10n.copy048,
                    value: controls?.useLocation ?? true,
                    onChanged: controls == null
                        ? null
                        : (v) => _set(location: v),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpaceTokens.s24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s20),
            child: Button(
              label: context.l10n.copy043,
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () async {
                final onHidden = widget.onHidden;
                await _hide(context, widget.serveId, onHidden);
                if (context.mounted) widget.close();
              },
            ),
          ),
          Center(
            child: Button(
              label: context.l10n.reportSheetTitleAd,
              kind: ButtonKind.ghost,
              onPressed: () =>
                  unawaited(showAdReport(context, serveId: widget.serveId)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReasonRow extends StatelessWidget {
  const _ReasonRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s8,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.lineHairline)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: colors.textPrimary),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Text(
              text,
              style: type.body.copyWith(color: colors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _ControlRow extends StatelessWidget {
  const _ControlRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s8,
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: colors.textPrimary),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: type.body.copyWith(color: colors.textPrimary),
                ),
                Text(
                  detail,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
          AppSwitch(value: value, onChanged: onChanged, semanticLabel: title),
        ],
      ),
    );
  }
}
