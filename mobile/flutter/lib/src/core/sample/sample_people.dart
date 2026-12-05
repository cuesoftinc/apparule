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

/// The canonical cast: the fifteen designers and twenty-five shoppers of the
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
        'Kumasi student. Kente for graduation, wax prints for everything '
        'else.',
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
        'Lyon. Caftans for my family’s weddings in Algiers, robes du '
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
        'Dubai. Kandura details, linen sets and tailoring for the Gulf '
        'summer.',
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
  SamplePerson(
    username: 'wanjiru.tailoring',
    displayName: 'Wanjiru Tailoring',
    city: 'Nairobi',
    role: SampleRole.designer,
    bio:
        'Tailoring for women and men in Nairobi. Sharp shoulders, kitenge '
        'and kanga details, fittings in Westlands.',
    verified: true,
  ),
  SamplePerson(
    username: 'thandi.studio',
    displayName: 'Thandi Nkosi Studio',
    city: 'Johannesburg',
    role: SampleRole.designer,
    bio:
        'Joburg tailoring and street-ready shweshwe. Made in Maboneng, '
        'shipped everywhere.',
    verified: true,
  ),
  SamplePerson(
    username: 'awa.dakar',
    displayName: 'Awa Sarr Couture',
    city: 'Dakar',
    role: SampleRole.designer,
    bio:
        'Grands boubous, kaftans et wax, cousus à Dakar. Teranga dans '
        'chaque couture.',
    verified: true,
  ),
  SamplePerson(
    username: 'salimata.paris',
    displayName: 'Salimata Paris',
    city: 'Paris',
    role: SampleRole.designer,
    bio:
        "Robes du soir et kaftans, de Paris à Dakar. Coupe française, "
        "couleurs d'Afrique de l'Ouest.",
    verified: true,
  ),
  SamplePerson(
    username: 'noor.dubai',
    displayName: 'Noor Modest',
    city: 'Dubai',
    role: SampleRole.designer,
    bio:
        'Modest wear for every occasion. Abayas, kaftans and linen sets, '
        'made to measure in Dubai.',
    verified: true,
  ),
  SamplePerson(
    username: 'jiwoo.han.studio',
    displayName: 'Jiwoo Han Studio',
    city: 'Seoul',
    role: SampleRole.designer,
    bio:
        'Seoul street style. Oversized shapes, layered techwear, quiet '
        'details. Small runs.',
    verified: true,
  ),
  SamplePerson(
    username: 'aiko.matsuda.tokyo',
    displayName: 'Aiko Matsuda Tokyo',
    city: 'Tokyo',
    role: SampleRole.designer,
    bio:
        'Kimono-inspired jackets and dresses from Tokyo, made with '
        'vintage and new Nishijin silk.',
    verified: true,
  ),
  SamplePerson(
    username: 'ibi.briggs',
    displayName: 'Ibinabo Briggs',
    city: 'Port Harcourt',
    role: SampleRole.shopper,
    bio: 'Port Harcourt. Tall, so I only buy what is cut to my length.',
  ),
  SamplePerson(
    username: 'amani.said',
    displayName: 'Amani Said',
    city: 'Mombasa',
    role: SampleRole.shopper,
    bio: 'Mombasa, old town. Kanga and kitenge, linen for the coast heat.',
  ),
  SamplePerson(
    username: 'aicha.kone',
    displayName: 'Aïcha Koné',
    city: 'Abidjan',
    role: SampleRole.shopper,
    bio: 'Abidjan. Boubous for ceremonies, pagnes for the rest of the week.',
  ),
  SamplePerson(
    username: 'fatou.ndiaye',
    displayName: 'Fatou Ndiaye',
    city: 'Dakar',
    role: SampleRole.shopper,
    bio: 'Dakar. Tabaski outfits planned a year ahead, wax and bazin only.',
  ),
  SamplePerson(
    username: 'sanne.devries',
    displayName: 'Sanne de Vries',
    city: 'Amsterdam',
    role: SampleRole.shopper,
    bio: 'Amsterdam. Cycling in wax-print jumpsuits, tall sizes only.',
  ),
  SamplePerson(
    username: 'giulia.fe',
    displayName: 'Giulia Ferrante',
    city: 'Rome',
    role: SampleRole.shopper,
    bio:
        'Rome. Planning a wedding with an African dress and Italian '
        'tailoring.',
  ),
  SamplePerson(
    username: 'imani.carter',
    displayName: 'Imani Carter',
    city: 'Atlanta',
    role: SampleRole.shopper,
    bio:
        'Atlanta. Collecting looks from the diaspora, aso-ebi for every '
        'wedding.',
  ),
  SamplePerson(
    username: 'sofia.reyes.la',
    displayName: 'Sofia Reyes',
    city: 'Los Angeles',
    role: SampleRole.shopper,
    bio: 'Los Angeles. Colour, embroidery and prints, always made to measure.',
  ),
  SamplePerson(
    username: 'tobenna.ugwu',
    displayName: 'Tobenna Ugwu',
    city: 'Houston',
    role: SampleRole.shopper,
    bio:
        'Houston, Nigerian American. Agbada for the family weddings back '
        'home.',
  ),
  SamplePerson(
    username: 'ayesha.rahman',
    displayName: 'Ayesha Rahman',
    city: 'Toronto',
    role: SampleRole.shopper,
    bio: 'Toronto. Modest wear and festival outfits, fitted by video call.',
  ),
  SamplePerson(
    username: 'seoyeon.park',
    displayName: 'Seo-yeon Park',
    city: 'Seoul',
    role: SampleRole.shopper,
    bio:
        'Seoul. Oversized shapes, layers and quiet details from small '
        'studios.',
  ),
  SamplePerson(
    username: 'haruto.nk',
    displayName: 'Haruto Nakamura',
    city: 'Tokyo',
    role: SampleRole.shopper,
    bio: 'Tokyo. Vintage textiles, workwear and jackets that fit properly.',
  ),
];

/// The person with [username]; throws when unknown (a dangling reference).
SamplePerson sampleOf(String username) =>
    samplePeople.firstWhere((p) => p.username == username);

/// The designers only.
Iterable<SamplePerson> get sampleDesigners =>
    samplePeople.where((p) => p.isDesigner);
