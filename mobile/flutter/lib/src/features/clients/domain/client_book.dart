import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';

/// The tailor's client book (R21): a designer's clients, their measurements
/// and the consent-based shares that link a client's own Apparule account
/// (R5). Mirrors `web/src/models/entities/client-book.ts`.

enum ShareStatus {
  pending,
  active,
  revoked,
  declined;

  static ShareStatus fromWire(String? name) => values.firstWhere(
    (status) => status.name == name,
    orElse: () => ShareStatus.revoked,
  );
}

enum ClientSort {
  name,
  measured,
  orders,
  added;

  /// The `sort` query value; the book's own order sends none.
  String? get wire => this == ClientSort.name ? null : this.name;
}

/// A client's link to their Apparule account, as the designer sees it.
class ClientShare {
  const ClientShare({
    required this.id,
    required this.status,
    required this.requestedByDesigner,
    required this.username,
    required this.displayName,
  });

  final String id;
  final ShareStatus status;
  final bool requestedByDesigner;
  final String username;
  final String displayName;
}

/// Where a consent link stands for a shop customer.
enum ConsentState {
  pending,
  granted,
  declined,
  withdrawn,
  expired,
  suspended,
  needsAgreement;

  static ConsentState? fromWire(String? name) => values
      .where(
        (state) =>
            state.name == name ||
            (state == needsAgreement && name == 'needs_agreement'),
      )
      .firstOrNull;
}

/// The consent link sent to a client with no account, as the designer sees it.
class ClientConsent {
  const ClientConsent({
    required this.state,
    required this.channel,
    required this.measures,
    required this.answeredByParent,
    required this.requestedAt,
    required this.expiresAt,
    required this.decidedAt,
    required this.withdrawnAt,
    this.askAgainAfter,
  });

  final ConsentState state;
  final String channel;
  final List<String> measures;
  final bool answeredByParent;
  final DateTime? requestedAt;
  final DateTime? expiresAt;
  final DateTime? decidedAt;
  final DateTime? withdrawnAt;

  /// When asking again becomes possible after a no or a withdrawal; null
  /// when it is possible now.
  final DateTime? askAgainAfter;
}

/// One entry of the book.
class Client {
  const Client({
    required this.id,
    required this.name,
    required this.contact,
    required this.notes,
    required this.template,
    required this.shared,
    required this.share,
    required this.measuredAt,
    required this.sessionCount,
    required this.orderCount,
    required this.createdAt,
    this.consent,
  });

  final String id;
  final String name;
  final String contact;
  final String notes;
  final MeasurementTemplate? template;

  /// The entry was made by the client's own share rather than by hand.
  final bool shared;
  final ClientShare? share;

  /// The consent link, once the designer has asked; null when never asked.
  final ClientConsent? consent;
  final DateTime? measuredAt;
  final int sessionCount;
  final int orderCount;
  final DateTime createdAt;

  bool get linked => share?.status == ShareStatus.active;

  /// Asked, not agreed: measuring and sending a copy wait for the answer.
  bool get awaitsConsent {
    final state = consent?.state;
    return state != null && state != ConsentState.granted;
  }
}

/// What a designer types for a client.
class ClientInput {
  const ClientInput({
    required this.name,
    this.contact = '',
    this.notes = '',
    this.template,
  });

  final String name;
  final String contact;
  final String notes;
  final MeasurementTemplate? template;
}

/// A session of a client: the designer's own (typed or photographed) or the
/// client's shared one.
class ClientSession {
  const ClientSession({
    required this.id,
    required this.fromClient,
    required this.method,
    required this.status,
    required this.inputHeightCm,
    required this.inputWeightKg,
    required this.measurements,
    required this.createdAt,
  });

  final String id;
  final bool fromClient;
  final String method;
  final SessionStatus status;
  final double? inputHeightCm;
  final double? inputWeightKg;
  final List<Measurement> measurements;
  final DateTime createdAt;

  bool get isManual => isManualMethod(method);

  /// A photo capture the designer took without a weight (R38).
  bool get lessAccurate => !fromClient && !isManual && inputWeightKg == null;
}

class ClientOrder {
  const ClientOrder({
    required this.id,
    required this.orderNumber,
    required this.caption,
    required this.status,
  });

  final String id;
  final String orderNumber;
  final String caption;
  final String status;
}

/// A client with their newest measurements, history and orders.
class ClientDetail {
  const ClientDetail({
    required this.client,
    required this.latest,
    required this.sessions,
    required this.orders,
  });

  final Client client;
  final List<Measurement> latest;
  final List<ClientSession> sessions;
  final List<ClientOrder> orders;
}

/// What a client sees of a share: the designer it names and its state.
class MeasurementShare {
  const MeasurementShare({
    required this.id,
    required this.status,
    required this.requestedByDesigner,
    required this.username,
    required this.displayName,
  });

  final String id;
  final ShareStatus status;
  final bool requestedByDesigner;
  final String username;
  final String displayName;

  String get title => displayName.trim().isEmpty ? '@$username' : displayName;
}

/// The newest value of each measure across [sessions], newest session first; a
/// typed value stands in for a less certain photo reading.
List<Measurement> latestOfSessions(List<ClientSession> sessions) {
  final sets = <MeasurementSet>[
    for (final s in sessions) (method: s.method, measurements: s.measurements),
  ];
  final seen = <String>{};
  return <Measurement>[
    for (final session in sessions)
      for (final m in session.measurements)
        if (seen.add(m.name)) typedStandsIn(m, sets),
  ];
}
