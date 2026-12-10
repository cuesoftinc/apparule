import 'package:apparule/l10n/generated/app_localizations_ar.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/ads_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ar = AppLocalizationsAr();

  test('a measurement name reads in the app language', () {
    expect(humanizeMeasureName('under_bust'), 'Under bust');
    expect(humanizeMeasureName('under_bust', ar), ar.measureNameUnderBust);
    expect(humanizeMeasureName('under_bust', ar), isNot('Under bust'));
    expect(humanizeMeasureName('odd_new_name', ar), 'Odd new name');
  });

  test('an ad call to action reads in the app language', () {
    expect(adCtaLabel('view_profile'), 'View Profile');
    expect(adCtaLabel('view_profile', ar), ar.adsCtaViewProfile);
    expect(adCtaLabel(null, ar), ar.adsCtaShopLook);
  });

  test('a review rejection code reads in the app language', () {
    expect(rejectionReasonText(ar, 'not_fashion'), ar.adsRejectNotFashion);
    expect(rejectionReasonText(ar, 'review_failed'), ar.adsRejectReviewFailed);
    expect(
      rejectionReasonText(ar, 'The image has too much text'),
      'The image has too much text',
    );
  });
}
