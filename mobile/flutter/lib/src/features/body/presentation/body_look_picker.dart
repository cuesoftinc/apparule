import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/swatch.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the look sheet ([BodyLookPicker] over the stored look). With
/// [closeOnTone] the sheet closes once a skin tone is saved, for a screen
/// that waits on the tone (Try On's picture); it resolves when it closes.
Future<void> showBodyLookSheet(
  BuildContext context, {
  bool closeOnTone = false,
}) => Sheet.show<void>(
  context,
  title: context.l10n.bodyLookSheetTitle,
  child: Consumer(
    builder: (sheetContext, ref, _) => switch (ref.watch(bodyLookProvider)) {
      AsyncValue(:final value?) => BodyLookPicker(
        look: value,
        onToneSaved: closeOnTone
            ? () => unawaited(Navigator.of(sheetContext).maybePop())
            : null,
      ),
      AsyncError() => StateMessage.loadFailed(
        sheetContext,
        message: sheetContext.l10n.bodyLookLoadFailed,
        onRetry: () => ref.invalidate(bodyLookProvider),
      ),
      _ => const _BodyLookSkeleton(),
    },
  ),
);

/// The row that opens the look sheet: the hairstyle and skin tone the body
/// wears now, or the ask for a tone until one is chosen. Empty while the look
/// is read; a failed read says so, with Retry.
class BodyLookRow extends ConsumerWidget {
  const BodyLookRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final read = ref.watch(bodyLookProvider);
    final look = read.value;
    if (look == null) {
      if (!read.hasError) return const SizedBox.shrink();
      return KeyedSubtree(
        key: const Key('body-look-row-failed'),
        child: StateMessage.loadFailed(
          context,
          message: l10n.bodyLookLoadFailed,
          onRetry: () => ref.invalidate(bodyLookProvider),
        ),
      );
    }
    return MenuItem(
      key: const Key('body-look-row'),
      icon: AppIcons.user,
      label: l10n.bodyLookRowTitle,
      detail: look.skinToneChosen
          ? l10n.bodyLookRowDetail(
              bodyHairLabel(l10n, look.hair),
              bodyToneLabel(l10n, look.skinTone),
            )
          : l10n.bodyLookRowAsk,
      onPressed: () => unawaited(showBodyLookSheet(context)),
    );
  }
}

/// BodyLookPicker({look, onToneSaved}) — what the 3D body wears: a
/// hairstyle, the hair (or hijab and head wrap fabric) colour and the skin
/// tone. A choice is saved on the profile and the body is built again; until
/// a skin tone is chosen it asks for one, once. [onToneSaved] runs after a
/// skin tone is saved.
class BodyLookPicker extends ConsumerStatefulWidget {
  const BodyLookPicker({required this.look, this.onToneSaved, super.key});

  final BodyLook look;

  /// A skin tone was saved.
  final VoidCallback? onToneSaved;

  @override
  ConsumerState<BodyLookPicker> createState() => _BodyLookPickerState();
}

class _BodyLookPickerState extends ConsumerState<BodyLookPicker> {
  bool _busy = false;
  bool _failed = false;

  Future<void> _choose(BodyLookChange change) async {
    setState(() {
      _busy = true;
      _failed = false;
    });
    var saved = false;
    try {
      // The look the save answers is kept: the look is not read again.
      await ref.read(bodyLookProvider.notifier).save(change);
      saved = true;
      // A 3D body on screen (Measure's, under the sheet) is built again in
      // the new look; where none is shown (it is autoDispose) invalidating
      // it reads and builds nothing.
      ref.invalidate(body3dProvider);
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (saved && change.skinTone != null && mounted) {
      widget.onToneSaved?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final look = widget.look;
    final wrap = look.isWrap;
    final colours = wrap ? bodyWrapColours : bodyHairColours;
    return Column(
      key: const Key('body-look'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
            child: AppBanner(
              message: l10n.bodyLookSaveFailed,
              tone: BannerTone.warn,
            ),
          ),
        _Heading(l10n.bodyLookHairstyle),
        Wrap(
          spacing: AppSpaceTokens.s8,
          runSpacing: AppSpaceTokens.s8,
          children: <Widget>[
            for (final hair in bodyHairStyles)
              AppChip(
                label: bodyHairLabel(l10n, hair),
                selected: look.hair == hair,
                onPressed: _busy
                    ? null
                    : () => unawaited(_choose(BodyLookChange(hair: hair))),
              ),
          ],
        ),
        if (look.hair != 'bald') ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s16),
          _Heading(wrap ? l10n.bodyLookFabric : l10n.bodyLookHairColour),
          _Swatches(
            colours: colours,
            selected: look.hairColour,
            label: (id) => bodyColourLabel(l10n, id),
            onPick: (id) => unawaited(_choose(BodyLookChange(hairColour: id))),
            enabled: !_busy,
          ),
        ],
        const SizedBox(height: AppSpaceTokens.s16),
        _Heading(l10n.bodyLookSkinTone),
        if (!look.skinToneChosen)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
            child: Text(
              l10n.bodyLookAskTone,
              key: const Key('skin-ask'),
              style:
                  Theme.of(
                    context,
                  ).extension<AppTypography>()!.caption.copyWith(
                    color: Theme.of(
                      context,
                    ).extension<AppColors>()!.textSecondary,
                  ),
            ),
          ),
        _Swatches(
          colours: bodySkinTones,
          selected: look.skinToneChosen ? look.skinTone : '',
          label: (id) => bodyToneLabel(l10n, id),
          onPick: (id) => unawaited(_choose(BodyLookChange(skinTone: id))),
          enabled: !_busy,
        ),
        SizedBox(
          height: AppSpaceTokens.s24,
          child: _busy
              ? Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    l10n.bodyLookBuilding,
                    key: const Key('body-look-building'),
                    style: Theme.of(context)
                        .extension<AppTypography>()!
                        .caption
                        .copyWith(
                          color: Theme.of(
                            context,
                          ).extension<AppColors>()!.textSecondary,
                        ),
                  ),
                )
              : null,
        ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
      child: Text(
        text,
        style: theme.extension<AppTypography>()!.caption.copyWith(
          color: theme.extension<AppColors>()!.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// The look sheet while the stored look is read: the three headings' rows
/// in the loaded layout.
class _BodyLookSkeleton extends StatelessWidget {
  const _BodyLookSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      key: Key('body-look-loading'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Skeleton.bone(height: 14, width: 80),
        SizedBox(height: AppSpaceTokens.s8),
        Skeleton.bone(height: 72),
        SizedBox(height: AppSpaceTokens.s16),
        Skeleton.bone(height: 14, width: 80),
        SizedBox(height: AppSpaceTokens.s8),
        Skeleton.bone(height: 44),
        SizedBox(height: AppSpaceTokens.s16),
        Skeleton.bone(height: 14, width: 80),
        SizedBox(height: AppSpaceTokens.s8),
        Skeleton.bone(height: 44),
      ],
    );
  }
}

class _Swatches extends StatelessWidget {
  const _Swatches({
    required this.colours,
    required this.selected,
    required this.label,
    required this.onPick,
    required this.enabled,
  });

  final Map<String, int> colours;
  final String selected;
  final String Function(String id) label;
  final ValueChanged<String> onPick;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    // Each swatch's 44 px tap slot keeps the circles 12 apart.
    return Wrap(
      children: <Widget>[
        for (final entry in colours.entries)
          AppSwatch.colour(
            color: Color(entry.value),
            semanticLabel: label(entry.key),
            selected: selected == entry.key,
            onPressed: enabled ? () => onPick(entry.key) : null,
          ),
      ],
    );
  }
}

String bodyHairLabel(AppLocalizations l10n, String id) => switch (id) {
  'afro' => l10n.bodyHairAfro,
  'twists' => l10n.bodyHairTwists,
  'locs' => l10n.bodyHairLocs,
  'braids' => l10n.bodyHairBraids,
  'low_cut' => l10n.bodyHairLowCut,
  'fade' => l10n.bodyHairFade,
  'bald' => l10n.bodyHairBald,
  'straight' => l10n.bodyHairStraight,
  'wavy' => l10n.bodyHairWavy,
  'bob' => l10n.bodyHairBob,
  'side_part' => l10n.bodyHairSidePart,
  'crop' => l10n.bodyHairCrop,
  'hijab' => l10n.bodyHairHijab,
  _ => l10n.bodyHairHeadWrap,
};

String bodyColourLabel(AppLocalizations l10n, String id) => switch (id) {
  'black' => l10n.bodyColourBlack,
  'dark_brown' => l10n.bodyColourDarkBrown,
  'brown' => l10n.bodyColourBrown,
  'auburn' => l10n.bodyColourAuburn,
  'burgundy' => l10n.bodyColourBurgundy,
  'blonde' => l10n.bodyColourBlonde,
  'grey' => l10n.bodyColourGrey,
  'white' => l10n.bodyColourWhite,
  'ivory' => l10n.bodyColourIvory,
  'navy' => l10n.bodyColourNavy,
  'sage' => l10n.bodyColourSage,
  'terracotta' => l10n.bodyColourTerracotta,
  _ => l10n.bodyColourDustyRose,
};

String bodyToneLabel(AppLocalizations l10n, String id) => switch (id) {
  'very_light' => l10n.bodyToneVeryLight,
  'light' => l10n.bodyToneLight,
  'light_medium' => l10n.bodyToneLightMedium,
  'medium' => l10n.bodyToneMedium,
  'medium_deep' => l10n.bodyToneMediumDeep,
  'deep' => l10n.bodyToneDeep,
  'very_deep' => l10n.bodyToneVeryDeep,
  _ => l10n.bodyToneEbony,
};
