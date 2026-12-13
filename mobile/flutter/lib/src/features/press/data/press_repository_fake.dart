import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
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
    this.viewer = 'chloe.mr',
  }) : _isAdult = isAdult ?? (() => true),
       _accreditations = <Accreditation>[...accreditations];

  /// The signed-in account's username: its own profile is public too.
  final String viewer;
  PressProfile? _profile;
  final bool Function() _isAdult;
  final List<Accreditation> _accreditations;
  final Map<String, PressKit> _kits = <String, PressKit>{
    'designer:adaora.studio': const PressKit(
      id: 'kit-adaora',
      published: true,
      bio: 'Adaora Studio builds made to measure gowns in Lagos.',
      contactHeld: true,
      images: <PressKitImage>[
        PressKitImage(id: 'p1', caption: 'Ivory gown'),
        PressKitImage(id: 'p2', caption: 'Ankara bomber'),
      ],
      lookbook: <PressKitImage>[PressKitImage(id: 'l1', caption: 'Opening')],
    ),
  };
  int _next = 1;

  /// The staff queue, seeded with one account in each state and kind.
  final List<StaffVerification> _queue = <StaffVerification>[
    _queued(
      VerificationKind.press,
      'amara.okafor',
      'Amara Okafor',
      'Lagos Style Weekly',
      const VerificationDetail(
        url: 'https://lagosstyleweekly.example',
        role: 'Fashion editor',
        country: 'Nigeria',
        about: 'Covers West African ready to wear for twelve years.',
      ),
      VerificationStatus.pending,
    ),
    _queued(
      VerificationKind.press,
      'sade.bello',
      'Sade Bello',
      'Accra Runway Review',
      const VerificationDetail(
        url: 'https://accrarunway.example',
        role: 'Staff writer',
        country: 'Ghana',
      ),
      VerificationStatus.verified,
    ),
    _queued(
      VerificationKind.buyer,
      'akosua.b',
      'Akosua Boateng',
      'Maison Nova Boutique',
      const VerificationDetail(
        url: 'https://maisonnova.example',
        role: 'boutique',
        city: 'Accra',
        country: 'Ghana',
        about: 'Two shops stocking African designers.',
      ),
      VerificationStatus.pending,
    ),
    _queued(
      VerificationKind.buyer,
      'tunde.k',
      'Tunde Kareem',
      'Kareem Concept Store',
      const VerificationDetail(
        role: 'retail_buyer',
        city: 'London',
        country: 'United Kingdom',
      ),
      VerificationStatus.rejected,
    ),
  ];

  static StaffVerification _queued(
    VerificationKind kind,
    String username,
    String displayName,
    String name,
    VerificationDetail detail,
    VerificationStatus status,
  ) => StaffVerification(
    kind: kind,
    person: AccountRef(
      id: 'acc-$username',
      username: username,
      displayName: displayName,
      pressVerified:
          kind == VerificationKind.press &&
          status == VerificationStatus.verified,
      buyerVerified:
          kind == VerificationKind.buyer &&
          status == VerificationStatus.verified,
    ),
    name: name,
    detail: detail,
    verification: Verification(
      status: status,
      evidenceUrl: 'https://proof.example/$username',
      evidenceNote: 'Staff badge and masthead page attached.',
      requestedAt: DateTime.utc(2026, 12, 8),
      decidedAt: status == VerificationStatus.pending
          ? null
          : DateTime.utc(2026, 12, 9),
    ),
  );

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
  Future<PagedPage<Accreditation>> myAccreditationsPage({
    String? cursor,
  }) async => pageOfList(<Accreditation>[..._accreditations], cursor);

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
  Future<PagedPage<Accreditation>> eventAccreditationsPage(
    String eventId, {
    String? cursor,
  }) async => pageOfList(<Accreditation>[
    for (final a in _accreditations)
      if (a.eventId == eventId) a,
  ], cursor);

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
      decisionNote: approve ? '' : 'We have no press seats left',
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

  bool get _verifiedPress => _profile?.verification.badge ?? false;

  PressKit _read(PressKit kit) =>
      kit.copyWith(downloadable: kit.canEdit || _verifiedPress);

  @override
  Future<PressKit> designerKit(String username) async =>
      _read(_kits['designer:$username'] ?? const PressKit());

  @override
  Future<PressKit> eventKit(String eventId) async =>
      _read(_kits['event:$eventId'] ?? const PressKit());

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
      lookbook: _kits[key]?.lookbook ?? const <PressKitImage>[],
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
      _kits[entry.key] = entry.value.copyWith(
        images: <PressKitImage>[
          for (final i in entry.value.images)
            if (i.id != imageId) i,
        ],
        lookbook: <PressKitImage>[
          for (final i in entry.value.lookbook)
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
    PressKitImageKind kind = PressKitImageKind.photo,
  }) async {
    maybeFailNext();
    final image = PressKitImage(
      id: 'img-${_kits.length}-${path.hashCode}-${_next++}',
      caption: caption,
      url: path,
    );
    for (final entry in _kits.entries.toList()) {
      if (entry.value.id != kitId) continue;
      _kits[entry.key] = kind == PressKitImageKind.lookbook
          ? entry.value.copyWith(
              lookbook: <PressKitImage>[...entry.value.lookbook, image],
            )
          : entry.value.copyWith(
              images: <PressKitImage>[...entry.value.images, image],
            );
    }
    return image;
  }

  @override
  Future<PagedPage<PressReplay>> replaysPage({String? cursor}) async =>
      const PagedPage<PressReplay>(<PressReplay>[]);

  PressKit? _kitById(String kitId) {
    for (final kit in _kits.values) {
      if (kit.id == kitId) return kit;
    }
    return null;
  }

  List<KitDownload> _files(PressKit kit) => <KitDownload>[
    for (var i = 0; i < kit.images.length; i++)
      KitDownload(
        id: kit.images[i].id,
        kind: PressKitImageKind.photo,
        caption: kit.images[i].caption,
        filename: 'photo-${(i + 1).toString().padLeft(2, '0')}.jpg',
        url: 'https://files.example/${kit.id}/photo-$i.jpg',
      ),
    for (var i = 0; i < kit.lookbook.length; i++)
      KitDownload(
        id: kit.lookbook[i].id,
        kind: PressKitImageKind.lookbook,
        caption: kit.lookbook[i].caption,
        filename: 'lookbook-${(i + 1).toString().padLeft(2, '0')}.jpg',
        url: 'https://files.example/${kit.id}/lookbook-$i.jpg',
      ),
  ];

  KitDownloads _downloadable(String kitId) {
    final kit = _kitById(kitId);
    if (kit == null) throw NotFoundError('No such press kit');
    if (!kit.canEdit) {
      if (_profile == null) {
        throw NoAccessError(
          'Turn on the press role first',
          reason: 'press_required',
        );
      }
      if (!_verifiedPress) {
        throw NoAccessError(
          'Downloads open once staff verify your press account',
          reason: 'press_unverified',
        );
      }
    }
    return KitDownloads(
      kitId: kitId,
      bio: kit.bio,
      files: _files(kit),
      expiresAt: DateTime.now().add(const Duration(minutes: 15)),
    );
  }

  @override
  Future<KitDownloads> kitDownloads(String kitId) async => _downloadable(kitId);

  @override
  Future<KitDownload> kitDownload(String kitId, String fileId) async {
    final file = _downloadable(kitId).files.where((f) => f.id == fileId);
    if (file.isEmpty) throw NotFoundError('No such file');
    return file.first;
  }

  @override
  Future<PressProfile> publicProfile(String username) async {
    final own = _profile;
    if (own != null && username == viewer) {
      return PressProfile(
        person: AccountRef(
          id: 'acc-$viewer',
          username: viewer,
          displayName: viewer,
          pressVerified: own.verification.badge,
        ),
        outlet: own.outlet,
        outletUrl: own.outletUrl,
        jobTitle: own.jobTitle,
        country: own.country,
        bio: own.bio,
        verification: Verification(status: own.verification.status),
      );
    }
    final queued = _queue.where(
      (q) => q.kind == VerificationKind.press && q.person.username == username,
    );
    if (queued.isEmpty) throw NotFoundError('Not a press account');
    final q = queued.first;
    return PressProfile(
      person: q.person,
      outlet: q.name,
      outletUrl: q.detail.url,
      jobTitle: q.detail.role,
      country: q.detail.country,
      bio: q.detail.about,
      verification: Verification(status: q.verification.status),
    );
  }

  @override
  Future<PressAccess> liveAccess(String streamId) async {
    final profile = _profile;
    if (profile == null) {
      throw NoAccessError(
        'Turn on the press role first',
        reason: 'press_required',
      );
    }
    final eventId = 'event-$streamId';
    final pass = _accreditations.where((a) => a.eventId == eventId).lastOrNull;
    final state = switch (pass?.state) {
      AccreditationState.requested => PressAccessState.requested,
      AccreditationState.approved => PressAccessState.approved,
      AccreditationState.declined => PressAccessState.declined,
      AccreditationState.withdrawn => PressAccessState.withdrawn,
      null => PressAccessState.none,
    };
    final verified = profile.verification.badge;
    return PressAccess(
      eventId: eventId,
      verified: verified,
      state: state,
      canRequest:
          verified &&
          (state == PressAccessState.none ||
              state == PressAccessState.declined ||
              state == PressAccessState.withdrawn),
      accreditationId: pass?.id,
      passCode: pass?.passCode,
      decisionNote: pass?.decisionNote ?? '',
    );
  }

  @override
  Future<PagedPage<StaffVerification>> staffQueuePage({
    required VerificationKind kind,
    VerificationStatus state = VerificationStatus.pending,
    String? cursor,
  }) async => pageOfList(<StaffVerification>[
    for (final item in _queue)
      if (item.kind == kind && item.verification.status == state) item,
  ], cursor);

  @override
  Future<StaffVerification> decideVerification(
    VerificationKind kind,
    String username, {
    required bool approve,
    String note = '',
  }) async {
    maybeFailNext();
    if (!approve && note.trim().isEmpty) {
      throw ApiFailure(
        'Say why it is not approved',
        status: 422,
        code: 'validation_failed',
      );
    }
    final index = _queue.indexWhere(
      (q) => q.kind == kind && q.person.username == username,
    );
    if (index < 0 ||
        _queue[index].verification.status != VerificationStatus.pending) {
      throw ApiFailure(
        'Nothing is waiting',
        status: 409,
        code: 'verification_not_pending',
      );
    }
    final old = _queue[index];
    final status = approve
        ? VerificationStatus.verified
        : VerificationStatus.rejected;
    return _queue[index] = StaffVerification(
      kind: old.kind,
      person: AccountRef(
        id: old.person.id,
        username: old.person.username,
        displayName: old.person.displayName,
        pressVerified: approve && kind == VerificationKind.press,
        buyerVerified: approve && kind == VerificationKind.buyer,
      ),
      name: old.name,
      detail: old.detail,
      verification: Verification(
        status: status,
        evidenceUrl: old.verification.evidenceUrl,
        evidenceNote: old.verification.evidenceNote,
        decisionNote: note.trim(),
        requestedAt: old.verification.requestedAt,
        decidedAt: DateTime.now(),
      ),
    );
  }
}
