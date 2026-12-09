import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';

/// In-memory press: a profile that checks itself as the API does (adults
/// only, the badge lost with a new outlet), passes handed out on approval,
/// and kits held until published.
class PressRepositoryFake with FailNextSeam implements PressRepository {
  PressRepositoryFake({
    this._profile,
    bool Function()? isAdult,
    List<Accreditation> accreditations = const <Accreditation>[],
  }) : _isAdult = isAdult ?? (() => true),
       _accreditations = <Accreditation>[...accreditations];

  PressProfile? _profile;
  final bool Function() _isAdult;
  final List<Accreditation> _accreditations;
  final Map<String, PressKit> _kits = <String, PressKit>{};
  int _next = 1;

  @override
  Future<PressProfile?> myProfile() async => _profile;

  @override
  Future<PressProfile> saveProfile(PressProfile profile) async {
    maybeFailNext();
    if (!_isAdult()) {
      throw NoAccessError(
        'Press accounts are for 18 and over',
        reason: 'age_band',
      );
    }
    final current = _profile;
    final keepsBadge =
        current != null &&
        current.verification.badge &&
        current.outlet == profile.outlet &&
        current.outletUrl == profile.outletUrl;
    return _profile = PressProfile(
      outlet: profile.outlet,
      outletUrl: profile.outletUrl,
      jobTitle: profile.jobTitle,
      country: profile.country,
      bio: profile.bio,
      verification: keepsBadge || current == null
          ? (current?.verification ?? const Verification())
          : const Verification(),
    );
  }

  @override
  Future<PressProfile> requestVerification({
    String evidenceUrl = '',
    String note = '',
  }) async {
    maybeFailNext();
    final current = _profile!;
    if (!current.verification.canRequest) {
      throw ApiFailure(
        'Already pending or done',
        status: 409,
        code: 'verification_not_open',
      );
    }
    return _profile = PressProfile(
      outlet: current.outlet,
      outletUrl: current.outletUrl,
      jobTitle: current.jobTitle,
      country: current.country,
      bio: current.bio,
      verification: Verification(
        status: VerificationStatus.pending,
        evidenceUrl: evidenceUrl,
        evidenceNote: note,
      ),
    );
  }

  @override
  Future<void> leave() async {
    maybeFailNext();
    _profile = null;
  }

  @override
  Future<List<Accreditation>> myAccreditations() async => <Accreditation>[
    ..._accreditations,
  ];

  @override
  Future<Accreditation> requestAccreditation(
    String eventId, {
    String note = '',
  }) async {
    maybeFailNext();
    if (_profile == null) {
      throw NoAccessError(
        'Turn on the press role first',
        reason: 'press_required',
      );
    }
    final accreditation = Accreditation(
      id: 'acc-${_next++}',
      eventId: eventId,
      state: AccreditationState.requested,
      note: note,
      eventTitle: 'Event $eventId',
      outlet: _profile!.outlet,
    );
    _accreditations.add(accreditation);
    return accreditation;
  }

  @override
  Future<void> withdrawAccreditation(String id) async {
    maybeFailNext();
    _accreditations.removeWhere((a) => a.id == id);
  }

  @override
  Future<List<Accreditation>> eventAccreditations(String eventId) async =>
      <Accreditation>[
        for (final a in _accreditations)
          if (a.eventId == eventId) a,
      ];

  @override
  Future<Accreditation> decideAccreditation(
    String id, {
    required bool approve,
  }) async {
    maybeFailNext();
    final index = _accreditations.indexWhere((a) => a.id == id);
    final old = _accreditations[index];
    final next = Accreditation(
      id: old.id,
      eventId: old.eventId,
      state: approve
          ? AccreditationState.approved
          : AccreditationState.declined,
      note: old.note,
      passCode: approve ? 'PRESS-ABCD-2345' : null,
      eventTitle: old.eventTitle,
      startsAt: old.startsAt,
      outlet: old.outlet,
      pressName: old.pressName,
      pressBadge: old.pressBadge,
    );
    _accreditations[index] = next;
    return next;
  }

  @override
  Future<PressKit> designerKit(String username) async =>
      _kits['designer:$username'] ?? const PressKit();

  @override
  Future<PressKit> eventKit(String eventId) async =>
      _kits['event:$eventId'] ?? const PressKit();

  PressKit _kit(PressKitDraft draft, String key) {
    final kit = PressKit(
      id: key,
      published: draft.published,
      bio: draft.bio,
      contact: PressContact(
        name: draft.contactName,
        email: draft.contactEmail,
        phone: draft.contactPhone,
      ),
      images: _kits[key]?.images ?? const <PressKitImage>[],
      canEdit: true,
    );
    return _kits[key] = kit;
  }

  @override
  Future<PressKit> saveDesignerKit(PressKitDraft draft) async {
    maybeFailNext();
    return _kit(draft, 'designer:me');
  }

  @override
  Future<PressKit> saveEventKit(String eventId, PressKitDraft draft) async {
    maybeFailNext();
    return _kit(draft, 'event:$eventId');
  }

  @override
  Future<void> removeKitImage(String kitId, String imageId) async {
    maybeFailNext();
    for (final entry in _kits.entries.toList()) {
      if (entry.value.id != kitId) continue;
      _kits[entry.key] = PressKit(
        id: entry.value.id,
        published: entry.value.published,
        bio: entry.value.bio,
        contact: entry.value.contact,
        canEdit: entry.value.canEdit,
        images: <PressKitImage>[
          for (final i in entry.value.images)
            if (i.id != imageId) i,
        ],
      );
    }
  }

  @override
  Future<PressKitImage> addKitImage(
    String kitId,
    String path, {
    String caption = '',
  }) async {
    maybeFailNext();
    final image = PressKitImage(
      id: 'img-${_kits.length}-${path.hashCode}',
      caption: caption,
      url: path,
    );
    for (final entry in _kits.entries.toList()) {
      if (entry.value.id != kitId) continue;
      _kits[entry.key] = PressKit(
        id: entry.value.id,
        published: entry.value.published,
        bio: entry.value.bio,
        contact: entry.value.contact,
        canEdit: entry.value.canEdit,
        images: <PressKitImage>[...entry.value.images, image],
      );
    }
    return image;
  }

  @override
  Future<List<PressReplay>> replays() async => const <PressReplay>[];
}
