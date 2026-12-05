import 'package:apparule/src/core/sample/sample_media.dart';

/// Who a person is in the sample world.
enum SampleRole { shopper, designer }

/// One person: a name, a face and a role fixed once, read identically by
/// every screen (a tray ring, a profile, a thread, a notification). Each is
/// a person of the local stack's international seed
/// (`api/common/internal/localseed/spec.json`): the same name, handle, city,
/// bio and photograph in both.
class SamplePerson {
  const SamplePerson({
    required this.username,
    required this.displayName,
    required this.city,
    required this.role,
    required this.bio,
    this.verified = false,
  });

  final String username;
  final String displayName;
  final String city;
  final SampleRole role;
  final String bio;
  final bool verified;

  bool get isDesigner => role == SampleRole.designer;

  /// The person's own avatar asset.
  String get avatarAsset => sampleAvatarAsset(username);
}

/// The canonical cast: eight designers and thirteen shoppers of the
/// international seed. The viewer and the designer persona match
/// `assets/seed/dev/me.json` and `designers.json`.
const List<SamplePerson> samplePeople = <SamplePerson>[
  SamplePerson(
    username: 'maisonadaora',
    displayName: 'Maison Adaora',
    city: 'Lagos',
    role: SampleRole.designer,
    bio:
        'Bridal and eveningwear, cut and beaded by hand in Lagos. Made to '
        'measure, two fittings included.',
    verified: true,
  ),
  SamplePerson(
    username: 'iyabo.asooke',
    displayName: 'Iyabo Aso-Oke House',
    city: 'Ibadan',
    role: SampleRole.designer,
    bio:
        'Aso-oke, adire and agbada from Ibadan. Hand-woven cloth, '
        'ceremony-ready finishing. We ship worldwide.',
    verified: true,
  ),
  SamplePerson(
    username: 'yabathreadclub',
    displayName: 'Yaba Thread Club',
    city: 'Lagos',
    role: SampleRole.designer,
    bio:
        'Streetwear from Yaba. Heavy cotton, boxy cuts, adire and ankara '
        'hits. Drops every few weeks.',
    verified: true,
  ),
  SamplePerson(
    username: 'aisha.garba.atelier',
    displayName: 'Aisha Garba Atelier',
    city: 'Abuja',
    role: SampleRole.designer,
    bio:
        'Modest wear and kaftans from Abuja. Soft fabrics, clean lines, made '
        'to your measurements.',
    verified: true,
  ),
  SamplePerson(
    username: 'atelier.ifeoma',
    displayName: 'Atelier Ifeoma',
    city: 'London',
    role: SampleRole.designer,
    bio:
        'Lagos-trained, London-made bridal and eveningwear. Fittings in '
        'Peckham, video fittings worldwide.',
    verified: true,
  ),
  SamplePerson(
    username: 'sartoria.marchetti',
    displayName: 'Sartoria Marchetti',
    city: 'Milan',
    role: SampleRole.designer,
    bio:
        'Sartoria milanese: giacche, abiti e cerimonia su misura. Anche per '
        'chi sposa un abito africano.',
    verified: true,
  ),
  SamplePerson(
    username: 'kemi.asoebi',
    displayName: 'Kemi Aso-Ebi House',
    city: 'Houston',
    role: SampleRole.designer,
    bio:
        'Aso-ebi and bridal for the Naija-American wedding season. Houston '
        'studio, ships across the US and home.',
    verified: true,
  ),
  SamplePerson(
    username: 'kente.kwabena',
    displayName: 'Kwabena Kente Studio',
    city: 'Accra',
    role: SampleRole.designer,
    bio:
        'Kente tailoring from Accra. Hand-woven strips from Bonwire, cut for '
        'modern wardrobes.',
    verified: true,
  ),
  SamplePerson(
    username: 'temi.adeyemi',
    displayName: 'Temitope Adeyemi',
    city: 'Lagos',
    role: SampleRole.shopper,
    bio:
        'Lagos girl who lives in ankara and lace. Saving looks for owambe '
        'season.',
  ),
  SamplePerson(
    username: 'obi.nnamdi',
    displayName: 'Obiageli Nnamdi',
    city: 'Enugu',
    role: SampleRole.shopper,
    bio: 'Enugu. Plus-size and proud, I want clothes that fit the first time.',
  ),
  SamplePerson(
    username: 'chinedu.ok',
    displayName: 'Chinedu Okeke',
    city: 'Lagos',
    role: SampleRole.shopper,
    bio:
        'Lekki, weekends on the rooftop. Agbada and sharp suits made to '
        'measure.',
  ),
  SamplePerson(
    username: 'lerato.dlm',
    displayName: 'Lerato Dlamini',
    city: 'Cape Town',
    role: SampleRole.shopper,
    bio:
        'Cape Town. Shweshwe dresses, Sunday markets and one great tailor '
        'wish list.',
  ),
  SamplePerson(
    username: 'akosua.b',
    displayName: 'Akosua Boateng',
    city: 'Kumasi',
    role: SampleRole.shopper,
    bio:
        'Kumasi student. Kente for graduation, wax prints for everything else.',
  ),
  SamplePerson(
    username: 'brian.otieno',
    displayName: 'Brian Otieno',
    city: 'Nairobi',
    role: SampleRole.shopper,
    bio: 'Nairobi. Tailored shirts and jackets, nothing off the rack.',
  ),
  SamplePerson(
    username: 'marcus.bellamy',
    displayName: 'Marcus Bellamy',
    city: 'New York',
    role: SampleRole.shopper,
    bio:
        'Brooklyn. Dashikis and made to measure suits for every cookout and '
        'wedding.',
  ),
  SamplePerson(
    username: 'chloe.mr',
    displayName: 'Chloe Mensah-Roberts',
    city: 'Manchester',
    role: SampleRole.shopper,
    bio: 'Manchester, Ghanaian roots. Mixing kente with British tailoring.',
  ),
  SamplePerson(
    username: 'ines.benali',
    displayName: 'Inès Benali',
    city: 'Lyon',
    role: SampleRole.shopper,
    bio:
        // ignore: avoid_escaping_inner_quotes, no straight ' in double quotes.
        'Lyon. Caftans for my family\u0027s weddings in Algiers, robes du '
        'soir for '
        'the rest.',
  ),
  SamplePerson(
    username: 'jonas.vogel',
    displayName: 'Jonas Vogel',
    city: 'Berlin',
    role: SampleRole.shopper,
    bio: 'Berlin. Clean cuts, dark colours, and one bold West African shirt.',
  ),
  SamplePerson(
    username: 'hessa.almarri',
    displayName: 'Hessa Al Marri',
    city: 'Doha',
    role: SampleRole.shopper,
    bio:
        'Doha. Abayas and evening wear, made to measure and delivered to the '
        'door.',
  ),
  SamplePerson(
    username: 'khalid.mansoori',
    displayName: 'Khalid Al Mansoori',
    city: 'Dubai',
    role: SampleRole.shopper,
    bio:
        'Dubai. Kandura details, linen sets and tailoring for the Gulf summer.',
  ),
  SamplePerson(
    username: 'ananya.iyer',
    displayName: 'Ananya Iyer',
    city: 'Mumbai',
    role: SampleRole.shopper,
    bio:
        'Mumbai. Silk, bright colour and a fusion wardrobe with West African '
        'prints.',
  ),
];

/// The person with [username]; throws when unknown (a dangling reference).
SamplePerson sampleOf(String username) =>
    samplePeople.firstWhere((p) => p.username == username);

/// The designers only.
Iterable<SamplePerson> get sampleDesigners =>
    samplePeople.where((p) => p.isDesigner);
