import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/swatch.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// BodyLookPicker({look}) — what the 3D body wears: a hairstyle, the hair (or
/// hijab and head wrap fabric) colour and the skin tone. A choice is saved on
/// the profile and the body is built again; until a skin tone is chosen it
/// asks for one, once.
class BodyLookPicker extends ConsumerStatefulWidget {
  const BodyLookPicker({required this.look, super.key});

  final BodyLook look;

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
    try {
      await ref.read(bodyLookRepositoryProvider).save(change);
      ref.invalidate(body3dProvider);
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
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
    return Wrap(
      spacing: AppSpaceTokens.s8,
      runSpacing: AppSpaceTokens.s8,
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
