import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ProviderContainer _as(ViewerPersona persona) {
  final container = ProviderContainer(
    overrides: fakeRepositoryOverrides(viewerPersona: persona),
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('every persona name parses back to itself', () {
    for (final persona in ViewerPersona.values) {
      expect(ViewerPersona.parse(persona.name), persona);
    }
    expect(ViewerPersona.parse('nobody'), ViewerPersona.shopper);
  });

  for (final (persona, role) in <(ViewerPersona, String)>[
    (ViewerPersona.organiser, organiserRole),
    (ViewerPersona.model, modelRole),
    (ViewerPersona.press, pressRole),
    (ViewerPersona.buyer, buyerRole),
  ]) {
    test('${persona.name} starts with the $role role', () async {
      final roles = await _as(persona).read(rolesRepositoryProvider).roles();
      expect(roles, <String>{role});
    });
  }

  test('the shopper starts with no role', () async {
    final roles = await _as(
      ViewerPersona.shopper,
    ).read(rolesRepositoryProvider).roles();
    expect(roles, isEmpty);
  });

  test('the press persona has a verified outlet', () async {
    final profile = await _as(
      ViewerPersona.press,
    ).read(pressRepositoryProvider).myProfile();
    expect(profile?.verification.badge, isTrue);
  });

  test('the buyer persona has a verified store', () async {
    final profile = await _as(
      ViewerPersona.buyer,
    ).read(wholesaleRepositoryProvider).myProfile();
    expect(profile?.verification.badge, isTrue);
  });

  test('only the staff persona is staff', () async {
    final staff = await _as(
      ViewerPersona.staff,
    ).read(signedInViewerProvider.future);
    final shopper = await _as(
      ViewerPersona.shopper,
    ).read(signedInViewerProvider.future);
    expect(staff.isStaff, isTrue);
    expect(staff.canHostEvents, isTrue);
    expect(shopper.isStaff, isFalse);
  });
}
