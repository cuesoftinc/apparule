import 'package:apparule/src/core/data/api_json.dart';

/// Where a press or buyer account stands with the staff check.
enum VerificationStatus {
  unverified,
  pending,
  verified,
  rejected;

  static VerificationStatus parse(Object? value) =>
      VerificationStatus.values.firstWhere(
        (s) => s.name == value,
        orElse: () => VerificationStatus.unverified,
      );
}

/// The check on a press or buyer account; the badge shows once it is
/// [VerificationStatus.verified].
class Verification {
  const Verification({
    this.status = VerificationStatus.unverified,
    this.evidenceUrl = '',
    this.evidenceNote = '',
    this.decisionNote = '',
    this.requestedAt,
    this.decidedAt,
  });

  factory Verification.fromJson(Map<String, dynamic> json) => Verification(
    status: VerificationStatus.parse(json['status']),
    evidenceUrl: json['evidence_url'] as String? ?? '',
    evidenceNote: json['evidence_note'] as String? ?? '',
    decisionNote: json['decision_note'] as String? ?? '',
    requestedAt: DateTime.tryParse(json['requested_at'] as String? ?? ''),
    decidedAt: DateTime.tryParse(json['decided_at'] as String? ?? ''),
  );

  final VerificationStatus status;
  final String evidenceUrl;
  final String evidenceNote;
  final String decisionNote;
  final DateTime? requestedAt;
  final DateTime? decidedAt;

  bool get badge => status == VerificationStatus.verified;

  /// A request can be sent when none is waiting or done.
  bool get canRequest =>
      status == VerificationStatus.unverified ||
      status == VerificationStatus.rejected;
}

/// A journalist's outlet, role and badge.
class PressProfile {
  const PressProfile({
    required this.outlet,
    this.outletUrl = '',
    this.jobTitle = '',
    this.country = '',
    this.bio = '',
    this.verification = const Verification(),
    this.person,
  });

  factory PressProfile.fromJson(Map<String, dynamic> json) => PressProfile(
    person: AccountRef.maybe(json['person']),
    outlet: json['outlet'] as String? ?? '',
    outletUrl: json['outlet_url'] as String? ?? '',
    jobTitle: json['job_title'] as String? ?? '',
    country: json['country'] as String? ?? '',
    bio: json['bio'] as String? ?? '',
    verification: Verification.fromJson(
      json['verification'] as Map<String, dynamic>? ?? const {},
    ),
  );

  final String outlet;
  final String outletUrl;
  final String jobTitle;
  final String country;
  final String bio;
  final Verification verification;

  /// Who the profile belongs to; read on the public profile only.
  final AccountRef? person;

  Map<String, Object?> toJson() => <String, Object?>{
    'outlet': outlet,
    'outlet_url': outletUrl,
    'job_title': jobTitle,
    'country': country,
    'bio': bio,
  };
}

enum AccreditationState {
  requested,
  approved,
  declined,
  withdrawn;

  static AccreditationState parse(Object? value) =>
      AccreditationState.values.firstWhere(
        (s) => s.name == value,
        orElse: () => AccreditationState.requested,
      );
}

/// A press request for an event; the pass exists once it is approved.
class Accreditation {
  const Accreditation({
    required this.id,
    required this.eventId,
    required this.state,
    this.note = '',
    this.decisionNote = '',
    this.passCode,
    this.eventTitle = '',
    this.startsAt,
    this.outlet = '',
    this.pressName = '',
    this.pressBadge = false,
  });

  factory Accreditation.fromJson(Map<String, dynamic> json) {
    final event = json['event'] as Map<String, dynamic>?;
    final press = json['press'] as Map<String, dynamic>?;
    final person = press?['person'] as Map<String, dynamic>?;
    final verification = press?['verification'] as Map<String, dynamic>?;
    return Accreditation(
      id: json['id'] as String,
      eventId: json['event_id'] as String,
      state: AccreditationState.parse(json['state']),
      note: json['note'] as String? ?? '',
      decisionNote: json['decision_note'] as String? ?? '',
      passCode: json['pass_code'] as String?,
      eventTitle: event?['title'] as String? ?? '',
      startsAt: event?['starts_at'] is String
          ? DateTime.tryParse(event!['starts_at'] as String)
          : null,
      outlet: press?['outlet'] as String? ?? '',
      pressName: person?['display_name'] as String? ?? '',
      pressBadge: verification?['badge'] as bool? ?? false,
    );
  }

  final String id;
  final String eventId;
  final AccreditationState state;
  final String note;
  final String decisionNote;
  final String? passCode;
  final String eventTitle;
  final DateTime? startsAt;
  final String outlet;
  final String pressName;
  final bool pressBadge;
}

class PressContact {
  const PressContact({this.name = '', this.email = '', this.phone = ''});

  final String name;
  final String email;
  final String phone;
}

class PressKitImage {
  const PressKitImage({required this.id, this.caption = '', this.url});

  factory PressKitImage.fromJson(Map<String, dynamic> json) => PressKitImage(
    id: json['id'] as String,
    caption: json['caption'] as String? ?? '',
    url: json['url'] as String?,
  );

  final String id;
  final String caption;
  final String? url;
}

/// Which list of a press kit a picture belongs to.
enum PressKitImageKind {
  photo,
  lookbook;

  static PressKitImageKind parse(Object? value) =>
      PressKitImageKind.values.firstWhere(
        (k) => k.name == value,
        orElse: () => PressKitImageKind.photo,
      );
}

/// One file a verified journalist downloads at original size; [url] is signed
/// and short lived.
class KitDownload {
  const KitDownload({
    required this.id,
    required this.kind,
    required this.filename,
    required this.url,
    this.caption = '',
    this.expiresAt,
  });

  factory KitDownload.fromJson(Map<String, dynamic> json) => KitDownload(
    id: json['id'] as String,
    kind: PressKitImageKind.parse(json['kind']),
    caption: json['caption'] as String? ?? '',
    filename: json['filename'] as String? ?? '',
    url: json['url'] as String? ?? '',
    expiresAt: DateTime.tryParse(json['expires_at'] as String? ?? ''),
  );

  final String id;
  final PressKitImageKind kind;
  final String caption;
  final String filename;
  final String url;
  final DateTime? expiresAt;
}

/// Every file of a kit for [KitDownloads.kitId], with the biography.
class KitDownloads {
  const KitDownloads({
    required this.kitId,
    this.bio = '',
    this.files = const <KitDownload>[],
    this.expiresAt,
  });

  factory KitDownloads.fromJson(Map<String, dynamic> json) => KitDownloads(
    kitId: json['kit_id'] as String? ?? '',
    bio: json['bio'] as String? ?? '',
    expiresAt: DateTime.tryParse(json['expires_at'] as String? ?? ''),
    files: <KitDownload>[
      for (final file in listOf(json['files'])) KitDownload.fromJson(file),
    ],
  );

  final String kitId;
  final String bio;
  final List<KitDownload> files;
  final DateTime? expiresAt;
}

/// What a designer or an event offers journalists; its owner controls it.
class PressKit {
  const PressKit({
    this.id,
    this.published = false,
    this.bio = '',
    this.contact,
    this.contactHeld = false,
    this.images = const <PressKitImage>[],
    this.lookbook = const <PressKitImage>[],
    this.downloadable = false,
    this.canEdit = false,
  });

  factory PressKit.fromJson(Map<String, dynamic> json) {
    final contact = json['contact'] as Map<String, dynamic>?;
    return PressKit(
      id: json['id'] as String?,
      published: json['published'] as bool? ?? false,
      bio: json['bio'] as String? ?? '',
      contact: contact == null
          ? null
          : PressContact(
              name: contact['name'] as String? ?? '',
              email: contact['email'] as String? ?? '',
              phone: contact['phone'] as String? ?? '',
            ),
      contactHeld: json['contact_held'] as bool? ?? false,
      images: <PressKitImage>[
        for (final image in listOf(json['images']))
          PressKitImage.fromJson(image),
      ],
      lookbook: <PressKitImage>[
        for (final page in listOf(json['lookbook']))
          PressKitImage.fromJson(page),
      ],
      downloadable: json['downloadable'] as bool? ?? false,
      canEdit: json['can_edit'] as bool? ?? false,
    );
  }

  final String? id;
  final bool published;
  final String bio;

  /// Shown to the owner and to verified press.
  final PressContact? contact;

  /// There is a contact, held back from this reader.
  final bool contactHeld;
  final List<PressKitImage> images;

  /// The pages of the lookbook, in order.
  final List<PressKitImage> lookbook;

  /// This reader may download the files: verified press, the owner or staff.
  final bool downloadable;
  final bool canEdit;

  PressKit copyWith({
    List<PressKitImage>? images,
    List<PressKitImage>? lookbook,
    bool? downloadable,
  }) => PressKit(
    id: id,
    published: published,
    bio: bio,
    contact: contact,
    contactHeld: contactHeld,
    images: images ?? this.images,
    lookbook: lookbook ?? this.lookbook,
    downloadable: downloadable ?? this.downloadable,
    canEdit: canEdit,
  );
}

/// A replay held for verified press before it opens to everyone.
class PressReplay {
  const PressReplay({
    required this.id,
    required this.caption,
    required this.designerName,
    this.posterUrl,
  });

  factory PressReplay.fromJson(Map<String, dynamic> json) => PressReplay(
    id: json['id'] as String,
    caption: json['caption'] as String? ?? '',
    designerName:
        (json['designer'] as Map<String, dynamic>?)?['display_name']
            as String? ??
        '',
    posterUrl:
        (json['playback'] as Map<String, dynamic>?)?['poster_url'] as String?,
  );

  final String id;
  final String caption;
  final String designerName;
  final String? posterUrl;
}

/// Which side of the staff queue an item is on.
enum VerificationKind {
  press,
  buyer;

  static VerificationKind parse(Object? value) => VerificationKind.values
      .firstWhere((k) => k.name == value, orElse: () => VerificationKind.press);
}

/// The outlet or company details a staff member weighs. For press: the
/// outlet link, job title, country and bio. For a buyer: the website, store
/// type, city, country and about.
class VerificationDetail {
  const VerificationDetail({
    this.url = '',
    this.role = '',
    this.city = '',
    this.country = '',
    this.about = '',
  });

  factory VerificationDetail.fromJson(Map<String, dynamic> json) =>
      VerificationDetail(
        url: json['url'] as String? ?? '',
        role: json['role'] as String? ?? '',
        city: json['city'] as String? ?? '',
        country: json['country'] as String? ?? '',
        about: json['about'] as String? ?? '',
      );

  final String url;
  final String role;
  final String city;
  final String country;
  final String about;
}

/// One account in the staff verification queue.
class StaffVerification {
  const StaffVerification({
    required this.kind,
    required this.person,
    required this.name,
    required this.verification,
    this.detail = const VerificationDetail(),
  });

  factory StaffVerification.fromJson(Map<String, dynamic> json) =>
      StaffVerification(
        kind: VerificationKind.parse(json['kind']),
        person: AccountRef.fromJson(mapOf(json['person'])),
        name: json['name'] as String? ?? '',
        detail: VerificationDetail.fromJson(mapOf(json['detail'])),
        verification: Verification.fromJson(mapOf(json['verification'])),
      );

  final VerificationKind kind;
  final AccountRef person;

  /// The outlet (press) or the store (buyer).
  final String name;
  final VerificationDetail detail;
  final Verification verification;
}

/// Where a journalist stands on getting into a ticketed live show.
enum PressAccessState {
  none,
  requested,
  approved,
  declined,
  withdrawn;

  static PressAccessState parse(Object? value) => PressAccessState.values
      .firstWhere((s) => s.name == value, orElse: () => PressAccessState.none);
}

/// What `GET /live/{id}/press-access` says about a verified journalist and
/// one ticketed show.
class PressAccess {
  const PressAccess({
    required this.eventId,
    this.verified = false,
    this.state = PressAccessState.none,
    this.canRequest = false,
    this.accreditationId,
    this.passCode,
    this.decisionNote = '',
  });

  factory PressAccess.fromJson(Map<String, dynamic> json) => PressAccess(
    eventId: json['event_id'] as String? ?? '',
    verified: json['verified'] as bool? ?? false,
    state: PressAccessState.parse(json['state']),
    canRequest: json['can_request'] as bool? ?? false,
    accreditationId: json['accreditation_id'] as String?,
    passCode: json['pass_code'] as String?,
    decisionNote: json['decision_note'] as String? ?? '',
  );

  final String eventId;
  final bool verified;
  final PressAccessState state;
  final bool canRequest;
  final String? accreditationId;
  final String? passCode;

  /// The host's note on a decline; empty when none was left.
  final String decisionNote;
}
