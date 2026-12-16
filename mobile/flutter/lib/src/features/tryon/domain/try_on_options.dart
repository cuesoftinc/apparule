import 'package:apparule/src/core/theme/tokens/color_tokens.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color;

/// One fabric of the picker and the material it gives the garment.
@immutable
class TryOnFabricOption {
  const TryOnFabricOption({
    required this.id,
    required this.name,
    required this.preset,
    required this.offeredByDesigner,
  });

  /// The designer's fabric id when [offeredByDesigner], else the preset's.
  final String id;
  final String name;

  /// Null for As Pictured: the glb's own material (read from the seller's
  /// photo and listing) is left as it is.
  final FabricPreset? preset;
  final bool offeredByDesigner;

  static const String asPicturedId = 'as-pictured';

  /// The first fabric and the default: the real item, as pictured. Its name
  /// is shown from the catalogue (`tryOnFabricAsPictured`), not from here.
  static const TryOnFabricOption asPictured = TryOnFabricOption(
    id: asPicturedId,
    name: 'As Pictured',
    preset: null,
    offeredByDesigner: false,
  );

  bool get isAsPictured => id == asPicturedId;
}

/// One colour of the picker; the first is the garment's own, Original.
@immutable
class TryOnColourOption {
  const TryOnColourOption({
    required this.id,
    required this.name,
    required this.hex,
    required this.offeredByDesigner,
  });

  final String id;
  final String name;
  final String hex;
  final bool offeredByDesigner;

  bool get isOriginal => id == ColourPreset.originalId;
}

/// The fabrics and colours a look offers: the designer's own when it
/// describes any, else the app's presets.
@immutable
class TryOnOptions {
  const TryOnOptions({required this.fabrics, required this.colours});

  factory TryOnOptions.of(TryOnLook look) {
    final base = look.garment3d?.baseColour;
    final original = ColourPreset.palette(base).first;
    return TryOnOptions(
      fabrics: look.fabrics.isEmpty
          ? <TryOnFabricOption>[
              TryOnFabricOption.asPictured,
              for (final preset in FabricPreset.all)
                TryOnFabricOption(
                  id: preset.id,
                  name: preset.name,
                  preset: preset,
                  offeredByDesigner: false,
                ),
            ]
          : <TryOnFabricOption>[
              TryOnFabricOption.asPictured,
              for (final fabric in look.fabrics)
                TryOnFabricOption(
                  id: fabric.id,
                  name: fabric.name,
                  preset: FabricPreset.forName(fabric.name),
                  offeredByDesigner: true,
                ),
            ],
      colours: <TryOnColourOption>[
        TryOnColourOption(
          id: original.id,
          name: original.name,
          hex: original.hex,
          offeredByDesigner: false,
        ),
        if (look.colours.isEmpty)
          for (final colour in ColourPreset.soft)
            TryOnColourOption(
              id: colour.id,
              name: colour.name,
              hex: colour.hex,
              offeredByDesigner: false,
            )
        else
          for (final colour in look.colours)
            TryOnColourOption(
              id: colour.id,
              name: colour.name,
              hex: ColourPreset.hexOf(_toneColour(colour.tone)),
              offeredByDesigner: true,
            ),
      ],
    );
  }

  final List<TryOnFabricOption> fabrics;
  final List<TryOnColourOption> colours;

  TryOnFabricOption? fabric(String? id) =>
      fabrics.where((f) => f.id == id).firstOrNull;

  TryOnColourOption? colour(String? id) =>
      colours.where((c) => c.id == id).firstOrNull;
}

Color _toneColour(GarmentTone tone) => switch (tone) {
  GarmentTone.indigo => AppColorTokensLight.garmentIndigo,
  GarmentTone.rose => AppColorTokensLight.garmentRose,
  GarmentTone.sage => AppColorTokensLight.garmentSage,
  GarmentTone.ivory => AppColorTokensLight.garmentIvory,
};
