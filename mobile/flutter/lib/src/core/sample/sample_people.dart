import 'package:apparule/src/core/sample/sample_media.dart';

/// Who a person is in the sample world.
enum SampleRole { shopper, designer }

/// One person: a name, a face and a role fixed once, read identically by
/// every screen (a tray ring, a profile, a thread, a notification).
class SamplePerson {
  const SamplePerson({
    required this.username,
    required this.displayName,
    required this.city,
    required this.role,
    this.bio,
    this.verified = false,
  });

  final String username;
  final String displayName;
  final String city;
  final SampleRole role;
  final String? bio;
  final bool verified;

  bool get isDesigner => role == SampleRole.designer;

  /// The person's own avatar asset.
  String get avatarAsset => sampleAvatarAsset(username);
}

/// The canonical cast. Usernames of the four seeded designers and the
/// viewer match `assets/seed/dev/designers.json` and `me.json`.
const List<SamplePerson> samplePeople = <SamplePerson>[
  SamplePerson(
    username: 'kiki.adeyemi',
    displayName: 'Kiki Adeyemi',
    city: 'Lagos',
    role: SampleRole.shopper,
  ),
  SamplePerson(
    username: 'amara.designs',
    displayName: 'Amara Designs',
    city: 'Lagos',
    role: SampleRole.designer,
    verified: true,
    bio: 'Ankara and contemporary tailoring. Lagos. Made to measure only.',
  ),
  SamplePerson(
    username: 'tunde.o',
    displayName: 'Tunde Okonkwo',
    city: 'Lagos',
    role: SampleRole.designer,
    verified: true,
    bio: 'Agbada, senator suits and sharp menswear.',
  ),
  SamplePerson(
    username: 'maisonbisi',
    displayName: 'Maison Bisi',
    city: 'Lagos',
    role: SampleRole.designer,
    verified: true,
  ),
  SamplePerson(
    username: 'eniola.stitches',
    displayName: 'Eniola Stitches',
    city: 'Abuja',
    role: SampleRole.designer,
    verified: true,
  ),
  SamplePerson(
    username: 'atelier.zainab',
    displayName: 'Atelier Zainab',
    city: 'Abuja',
    role: SampleRole.designer,
    verified: true,
    bio: 'Aso oke and ankara, made to measure in Abuja.',
  ),
  SamplePerson(
    username: 'kola.studio',
    displayName: 'Kola Studio',
    city: 'Lagos',
    role: SampleRole.designer,
    verified: true,
    bio: 'Bespoke tailoring, cut to your measure.',
  ),
  SamplePerson(
    username: 'house.of.ade',
    displayName: 'House of Ade',
    city: 'Lagos',
    role: SampleRole.designer,
    verified: true,
  ),
  SamplePerson(
    username: 'house.of.aso',
    displayName: 'House of Aso',
    city: 'Ibadan',
    role: SampleRole.designer,
    verified: true,
  ),
  SamplePerson(
    username: 'nneka.obi',
    displayName: 'Nneka Obi',
    city: 'Lagos',
    role: SampleRole.shopper,
  ),
  SamplePerson(
    username: 'chidi.okafor',
    displayName: 'Chidi Okafor',
    city: 'Enugu',
    role: SampleRole.shopper,
  ),
  SamplePerson(
    username: 'femi',
    displayName: 'Femi',
    city: 'Lagos',
    role: SampleRole.shopper,
  ),
  SamplePerson(
    username: 'tolu.adeyemi',
    displayName: 'Tolu Adeyemi',
    city: 'Ibadan',
    role: SampleRole.shopper,
  ),
  SamplePerson(
    username: 'emeka.eze',
    displayName: 'Emeka Eze',
    city: 'Port Harcourt',
    role: SampleRole.shopper,
  ),
  SamplePerson(
    username: 'tunde.bello',
    displayName: 'Tunde Bello',
    city: 'Lagos',
    role: SampleRole.shopper,
  ),
];

/// The person with [username]; throws when unknown (a dangling reference).
SamplePerson sampleOf(String username) =>
    samplePeople.firstWhere((p) => p.username == username);

/// The designers only.
Iterable<SamplePerson> get sampleDesigners =>
    samplePeople.where((p) => p.isDesigner);
