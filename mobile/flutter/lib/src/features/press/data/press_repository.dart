import 'package:apparule/src/features/press/data/press_repository_fake.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Press accounts: the outlet profile and its badge, event accreditation,
/// press kits and the replays held for press.
abstract class PressRepository {
  /// The journalist's own profile; null when the press role is off.
  Future<PressProfile?> myProfile();

  /// Turns the press role on and saves the outlet details. An account under
  /// 18 is refused with a no-access error (reason `age_band`).
  Future<PressProfile> saveProfile(PressProfile profile);

  /// Asks staff to verify the outlet.
  Future<PressProfile> requestVerification({
    String evidenceUrl = '',
    String note = '',
  });

  /// Turns the press role off.
  Future<void> leave();

  Future<List<Accreditation>> myAccreditations();

  Future<Accreditation> requestAccreditation(String eventId, {String note});

  Future<void> withdrawAccreditation(String id);

  /// The host's list of requests for [eventId].
  Future<List<Accreditation>> eventAccreditations(String eventId);

  Future<Accreditation> decideAccreditation(String id, {required bool approve});

  Future<PressKit> designerKit(String username);

  Future<PressKit> eventKit(String eventId);

  Future<PressKit> saveDesignerKit(PressKitDraft draft);

  Future<PressKit> saveEventKit(String eventId, PressKitDraft draft);

  Future<void> removeKitImage(String kitId, String imageId);

  /// Uploads the picture at [path] and approves it for press use.
  Future<PressKitImage> addKitImage(
    String kitId,
    String path, {
    String caption = '',
  });

  /// Replays still held for verified press.
  Future<List<PressReplay>> replays();
}

/// The text of a press kit as the owner saves it.
class PressKitDraft {
  const PressKitDraft({
    required this.bio,
    required this.published,
    this.contactName = '',
    this.contactEmail = '',
    this.contactPhone = '',
  });

  final String bio;
  final bool published;
  final String contactName;
  final String contactEmail;
  final String contactPhone;

  Map<String, Object?> toJson() => <String, Object?>{
    'bio': bio,
    'published': published,
    'contact_name': contactName,
    'contact_email': contactEmail,
    'contact_phone': contactPhone,
  };
}

/// Overridden per entrypoint (di.dart); a scope that sets none reads the
/// in-memory fake.
final Provider<PressRepository> pressRepositoryProvider =
    Provider<PressRepository>((ref) => PressRepositoryFake());
