import 'package:apparule/l10n/generated/app_localizations_ar.dart';
import 'package:apparule/l10n/generated/app_localizations_en.dart';
import 'package:apparule/l10n/generated/app_localizations_fr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final en = AppLocalizationsEn();
  final fr = AppLocalizationsFr();
  final ar = AppLocalizationsAr();

  test('one of something reads in the singular', () {
    expect(en.wholesaleMinOrder(1), 'Minimum order: 1 piece');
    expect(en.wholesaleLead(1), 'Lead time: 1 day');
    expect(en.vaultSessionCount(1), '1 measurement');
    expect(en.tryOnReadyIn(1), 'Ready in 1 day');
    expect(fr.wholesaleFromUnits(1), 'À partir de 1 pièce');
  });

  test('many of something keep the plural wording', () {
    expect(en.wholesaleMinOrder(3), 'Minimum order: 3 pieces');
    expect(en.vaultSessionCount(17), '17 measurements');
    expect(en.exploreOutfitsSection(0), 'Outfits · 0 results');
    expect(fr.wholesaleFromUnits(3), 'À partir de 3 pièces');
  });

  test('Arabic uses its own number forms', () {
    expect(ar.wholesaleFromUnits(2), contains('قطعتان'));
    expect(ar.wholesaleFromUnits(5), contains('5 قطع'));
    expect(ar.wholesaleFromUnits(1), contains('قطعة واحدة'));
  });
}
