import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:apparule/src/features/tryon/domain/try_on_options.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:flutter_test/flutter_test.dart';

TryOnLook _bare({String? baseColour}) => TryOnLook(
  id: 'p',
  designer: 'Ade',
  city: '',
  title: 'Dress',
  fabrics: const <TryOnFabric>[],
  colours: const <TryOnColour>[],
  fitPoints: const <TryOnFitPoint>[],
  sizeLabel: '',
  sizeNote: '',
  leadDays: 0,
  garment3d: Garment3d(
    status: Garment3dStatus.ready,
    kind: Garment3dKind.sketch,
    glbUrl: 'https://example.test/g.glb',
    baseColour: baseColour,
  ),
);

void main() {
  group('garment3dFromJson', () {
    test('reads the four statuses', () {
      for (final status in Garment3dStatus.values) {
        final garment = garment3dFromJson(<String, Object?>{
          'status': status.name,
          'kind': 'post',
        });
        expect(garment!.status, status);
      }
    });

    test('null, a non-map and an unknown status read as none', () {
      expect(garment3dFromJson(null), isNull);
      expect(garment3dFromJson('ready'), isNull);
      expect(garment3dFromJson(<String, Object?>{'status': 'baked'}), isNull);
    });

    test('ready needs a glb', () {
      expect(
        garment3dFromJson(<String, Object?>{
          'status': 'ready',
          'kind': 'post',
          'glb_url': null,
        })!.isReady,
        isFalse,
      );
    });
  });

  group('options', () {
    test('a look with none offers the app presets and soft palette', () {
      final options = TryOnOptions.of(_bare(baseColour: '#8E9AB5'));
      expect(options.fabrics.map((f) => f.name), <String>[
        'As Pictured',
        'Plain Cotton',
        'Satin',
        'Velvet',
        'Lace',
        'Linen',
        'Ankara-Style Matte',
      ]);
      expect(options.fabrics.first.isAsPictured, isTrue);
      expect(options.fabrics.every((f) => !f.offeredByDesigner), isTrue);
      expect(options.colours, hasLength(9));
      expect(options.colours.first.name, 'Original');
      expect(options.colours.first.hex, '#8e9ab5');
      expect(options.colours.first.isOriginal, isTrue);
      expect(options.colours.skip(1).map((c) => c.hex).toSet(), hasLength(8));
    });

    test('Original is white when the garment names no colour', () {
      expect(TryOnOptions.of(_bare()).colours.first.hex, '#ffffff');
    });

    test('a malformed base colour never reaches the viewer', () {
      expect(
        TryOnOptions.of(_bare(baseColour: "red'; alert(1)")).colours.first.hex,
        '#ffffff',
      );
    });

    test("the designer's own fabrics and colours replace the presets", () {
      final options = TryOnOptions.of(TryOnRepositoryFake.figmaLook('p'));
      expect(options.fabrics.map((f) => f.id), <String>[
        'as-pictured',
        'ankara',
        'aso-oke',
        'lace',
      ]);
      expect(options.fabrics.first.isAsPictured, isTrue);
      expect(options.fabrics.first.preset, isNull);
      expect(options.fabrics.skip(1).every((f) => f.offeredByDesigner), isTrue);
      expect(options.fabrics.last.preset!.id, 'lace');
      expect(options.fabrics[1].preset!.id, 'ankara-style');
      expect(options.colours.map((c) => c.id), <String>[
        'original',
        'indigo',
        'rose',
        'sage',
        'ivory',
      ]);
      expect(options.fabric('lace')!.name, 'Lace');
      expect(options.colour('nope'), isNull);
    });
  });

  group('FabricPreset', () {
    test('every preset is a believable cloth', () {
      for (final preset in FabricPreset.all) {
        expect(preset.roughness, inInclusiveRange(0, 1));
        expect(preset.sheen, inInclusiveRange(0, 1));
      }
      expect(
        FabricPreset.satin.roughness,
        lessThan(FabricPreset.linen.roughness),
      );
      expect(FabricPreset.velvet.sheen, greaterThan(FabricPreset.linen.sheen));
    });

    test('an unknown fabric name is plain cotton', () {
      expect(FabricPreset.forName('Mystery Weave'), FabricPreset.plainCotton);
    });
  });

  group('TryOnAppearance', () {
    test('the script sets colour, roughness and metalness in place', () {
      const appearance = TryOnAppearance(
        fabric: FabricPreset.satin,
        colourHex: '#d9a7a8',
      );
      final script = appearance.script;
      expect(script, contains('"colour":"#d9a7a8"'));
      expect(script, contains('"roughness":0.3'));
      expect(script, contains('setBaseColorFactor'));
      expect(script, contains('setRoughnessFactor'));
      expect(script, contains('setMetallicFactor'));
    });

    test("the garment's own values restore from a null fabric and colour", () {
      const appearance = TryOnAppearance();
      expect(appearance.script, contains('"colour":null'));
      expect(appearance.script, contains('"roughness":null'));
    });

    test('equal appearances are equal', () {
      expect(
        const TryOnAppearance(fabric: FabricPreset.linen, colourHex: '#fff000'),
        const TryOnAppearance(fabric: FabricPreset.linen, colourHex: '#fff000'),
      );
      expect(
        const TryOnAppearance(fabric: FabricPreset.linen),
        isNot(const TryOnAppearance(fabric: FabricPreset.satin)),
      );
    });
  });
}
