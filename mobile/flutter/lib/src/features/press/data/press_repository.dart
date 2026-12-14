import 'package:apparule/src/core/paging/paged_state.dart';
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

  Future<PagedPage<Accreditation>> myAccreditationsPage({String? cursor});

  Future<Accreditation> requestAccreditation(String eventId, {String note});

  Future<void> withdrawAccreditation(String id);

  /// The host's list of requests for [eventId].
  Future<PagedPage<Accreditation>> eventAccreditationsPage(
    String eventId, {
    String? cursor,
  });

  Future<Accreditation> decideAccreditation(String id, {required bool approve});

  Future<PressKit> designerKit(String username);

  Future<PressKit> eventKit(String eventId);

  Future<PressKit> saveDesignerKit(PressKitDraft draft);

  Future<PressKit> saveEventKit(String eventId, PressKitDraft draft);

  Future<void> removeKitImage(String kitId, String imageId);

  /// Uploads the picture at [path] and approves it for press use, as a photo
  /// or as a page of the lookbook.
  Future<PressKitImage> addKitImage(
    String kitId,
    String path, {
    String caption = '',
    PressKitImageKind kind = PressKitImageKind.photo,
  });

  /// Replays still held for verified press.
  Future<PagedPage<PressReplay>> replaysPage({String? cursor});

  /// Every file of the kit at original size, with fresh signed links. Verified
  /// press, the kit's owner and staff only; others get a no-access error.
  Future<KitDownloads> kitDownloads(String kitId);

  /// One file of the kit with a fresh signed link.
  Future<KitDownload> kitDownload(String kitId, String fileId);

  /// A press account's public profile; a not-found error when [username]
  /// holds no press role.
  Future<PressProfile> publicProfile(String username);

  /// Where the signed-in journalist stands on a ticketed live show. A no-access
  /// error with reason `press_required` when the press role is off.
  Future<PressAccess> liveAccess(String streamId);

  /// The staff queue of [kind] accounts in [state] (staff only).
  Future<PagedPage<StaffVerification>> staffQueuePage({
    required VerificationKind kind,
    VerificationStatus state = VerificationStatus.pending,
    String? cursor,
  });

  /// Staff approve or reject [username]'s [kind] account. Rejecting needs a
  /// [note]. A 409 `verification_not_pending` when nothing is waiting.
  Future<StaffVerification> decideVerification(
    VerificationKind kind,
    String username, {
    required bool approve,
    String note = '',
  });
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
