import 'package:apparule/src/core/theme/tokens/color_tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Where the 3D garment of a post or sketch is in its making.
enum Garment3dStatus { queued, processing, ready, failed }

/// What the 3D garment was made from.
enum Garment3dKind { post, sketch }

/// The 3D garment the API serves with a look (`garment_3d`).
@immutable
class Garment3d {
  const Garment3d({
    required this.status,
    required this.kind,
    this.glbUrl,
    this.previewUrl,
    this.wearer,
    this.baseColour,
  });

  final Garment3dStatus status;
  final Garment3dKind kind;
  final String? glbUrl;
  final String? previewUrl;

  /// `female` or `male`: the body the garment was cut for.
  final String? wearer;

  /// The garment's own colour as `#rrggbb`.
  final String? baseColour;

  /// Ready to try on: Try On turns on by itself at this point.
  bool get isReady => status == Garment3dStatus.ready && glbUrl != null;
}

/// The `garment_3d` of a look, or null when it is absent or unreadable.
Garment3d? garment3dFromJson(Object? json) {
  if (json is! Map) return null;
  final status = Garment3dStatus.values
      .where((s) => s.name == json['status'])
      .firstOrNull;
  if (status == null) return null;
  String? text(String key) => switch (json[key]) {
    final String v when v.isNotEmpty => v,
    _ => null,
  };
  return Garment3d(
    status: status,
    kind: json['kind'] == 'sketch' ? Garment3dKind.sketch : Garment3dKind.post,
    glbUrl: text('glb_url'),
    previewUrl: text('preview_url'),
    wearer: text('wearer'),
    baseColour: text('base_colour'),
  );
}

/// How a fabric reads in the viewer: the glTF roughness and metalness set on
/// the garment's material, and the sheen the surface should carry (the
/// viewer's material API cannot set sheen, so it is kept for the renderer
/// that can).
@immutable
class FabricPreset {
  const FabricPreset({
    required this.id,
    required this.name,
    required this.roughness,
    required this.sheen,
    this.metalness = 0,
  });

  final String id;
  final String name;
  final double roughness;
  final double sheen;
  final double metalness;

  static const FabricPreset plainCotton = FabricPreset(
    id: 'plain-cotton',
    name: 'Plain Cotton',
    roughness: 0.9,
    sheen: 0.1,
  );
  static const FabricPreset satin = FabricPreset(
    id: 'satin',
    name: 'Satin',
    roughness: 0.3,
    sheen: 0.9,
  );
  static const FabricPreset velvet = FabricPreset(
    id: 'velvet',
    name: 'Velvet',
    roughness: 0.85,
    sheen: 1,
  );
  static const FabricPreset lace = FabricPreset(
    id: 'lace',
    name: 'Lace',
    roughness: 0.75,
    sheen: 0.3,
  );
  static const FabricPreset linen = FabricPreset(
    id: 'linen',
    name: 'Linen',
    roughness: 0.95,
    sheen: 0.05,
  );
  static const FabricPreset ankara = FabricPreset(
    id: 'ankara-style',
    name: 'Ankara-Style Matte',
    roughness: 0.8,
    sheen: 0.15,
  );

  /// The fabrics the app offers when the designer described none.
  static const List<FabricPreset> all = <FabricPreset>[
    plainCotton,
    satin,
    velvet,
    lace,
    linen,
    ankara,
  ];

  /// The preset a designer's own fabric name reads as: the first preset whose
  /// name or id the fabric's name holds, else plain cotton.
  static FabricPreset forName(String name) {
    final key = name.toLowerCase();
    for (final preset in all) {
      final first = preset.name.toLowerCase().split(' ').first;
      if (key.contains(first) || key.contains(preset.id)) return preset;
    }
    if (key.contains('ankara') || key.contains('aso')) return ankara;
    return plainCotton;
  }
}

/// One colour of the picker: `#rrggbb` for the viewer, and the swatch.
@immutable
class ColourPreset {
  const ColourPreset({required this.id, required this.name, required this.hex});

  final String id;
  final String name;
  final String hex;

  /// The id of the garment's own colour, first in the palette.
  static const String originalId = 'original';

  Color get color => Color(int.parse('FF${hex.substring(1)}', radix: 16));

  /// `#rrggbb` of [color].
  static String hexOf(Color color) {
    final rgb = color.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0')}';
  }

  /// The eight soft colours, from the design tokens' garment colours and
  /// tints.
  static final List<ColourPreset> soft = <ColourPreset>[
    _soft('indigo-mist', 'Indigo Mist', AppColorTokensLight.garmentIndigo),
    _soft('rose-dust', 'Rose Dust', AppColorTokensLight.garmentRose),
    _soft('sage-mist', 'Sage Mist', AppColorTokensLight.garmentSage),
    _soft('ivory-cream', 'Ivory Cream', AppColorTokensLight.garmentIvory),
    _soft('lilac', 'Lilac', AppColorTokensLight.violetSoft),
    _soft('mint', 'Mint', AppColorTokensLight.stateFitsTint),
    _soft('peach', 'Peach', AppColorTokensLight.stateTightTint),
    _soft('lavender-mist', 'Lavender Mist', AppColorTokensLight.accentTint),
  ];

  /// The palette: the garment's own [baseColour] first as Original (a white
  /// stand-in restores the garment's own texture when none is served), then
  /// the eight soft colours.
  static List<ColourPreset> palette(String? baseColour) => <ColourPreset>[
    ColourPreset(
      id: originalId,
      name: 'Original',
      hex: _validHex(baseColour) ?? '#ffffff',
    ),
    ...soft,
  ];

  static final RegExp _hexPattern = RegExp(r'^#[0-9a-fA-F]{6}$');

  static String? _validHex(String? value) =>
      value != null && _hexPattern.hasMatch(value) ? value.toLowerCase() : null;
}

ColourPreset _soft(String id, String name, Color color) =>
    ColourPreset(id: id, name: name, hex: ColourPreset.hexOf(color));
