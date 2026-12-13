import 'package:apparule/l10n/generated/app_localizations_ar.dart';
import 'package:apparule/l10n/generated/app_localizations_en.dart';
import 'package:apparule/l10n/generated/app_localizations_fr.dart';
import 'package:apparule/l10n/generated/app_localizations_pt.dart';
import 'package:apparule/l10n/generated/app_localizations_sw.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final en = AppLocalizationsEn();
  final fr = AppLocalizationsFr();
  final ar = AppLocalizationsAr();
  final pt = AppLocalizationsPt();
  final sw = AppLocalizationsSw();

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

  test('French and Portuguese read zero as singular, as their '
      'grammar does', () {
    expect(fr.homeAgoMinutes(0), 'il y a 0 minute');
    expect(fr.homeAgoMinutes(1), 'il y a 1 minute');
    expect(fr.homeAgoMinutes(2), 'il y a 2 minutes');
    expect(pt.homeAgoHours(0), 'há 0 hora');
    expect(pt.homeAgoHours(2), 'há 2 horas');
    expect(fr.storyReactions(0), '0 réaction');
    expect(pt.clientMeasuredAgo(0), 'Medido hoje');
    expect(pt.clientMeasuredAgo(1), 'Medido há 1 dia');
    expect(fr.reviewsCount(0), 'Aucun avis');
    expect(fr.reviewsCount(1), '1 avis');
  });

  test('Swahili names one of something in the singular', () {
    expect(sw.vaultSessionCount(1), 'kipimo kimoja');
    expect(sw.vaultSessionCount(4), 'vipimo 4');
    expect(sw.wholesaleMinOrder(1), 'Oda ya chini: kipande kimoja');
    expect(sw.wholesaleFromUnits(6), 'Kuanzia vipande 6');
    expect(sw.exploreOutfitsSection(1), 'Mavazi · tokeo moja');
    expect(sw.tryOnReadyIn(1), 'Tayari ndani ya siku moja');
    expect(sw.tryOnReadyIn(3), 'Tayari ndani ya siku 3');
    expect(sw.profileVaultTooltip(1), contains('siku moja iliyopita'));
    expect(sw.profileVaultTooltip(2), contains('siku 2 zilizopita'));
  });

  test('Arabic uses its own number forms', () {
    expect(ar.wholesaleFromUnits(2), contains('قطعتان'));
    expect(ar.wholesaleFromUnits(5), contains('5 قطع'));
    expect(ar.wholesaleFromUnits(1), contains('قطعة واحدة'));
  });
}
