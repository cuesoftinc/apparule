import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';

/// The client book kept in memory, answering as the API does: names are
/// required, a link needs the client's consent, and a revoked share reads
/// nothing of the client's. Seeded with a small book so every state shows.
class ClientBookRepositoryFake implements ClientBookRepository {
  ClientBookRepositoryFake({DateTime? now, bool seed = true})
    : _now = now ?? DateTime.now() {
    if (seed) _seed();
  }

  final DateTime _now;
  int _next = 0;
  final List<_Entry> _book = <_Entry>[];
  final List<MeasurementShare> _mine = <MeasurementShare>[];

  /// What a shared client's own vault holds, by username.
  final Map<String, Map<String, double>> _vaults =
      <String, Map<String, double>>{
        'kiki.adeyemi': <String, double>{
          'shoulder': 42.5,
          'bust': 96.5,
          'under_bust': 86,
          'waist': 78.5,
          'hip': 101.5,
        },
      };

  String _id(String prefix) => '$prefix-${_next++}';

  DateTime _ago(int days) => _now.subtract(Duration(days: days));

  Measurement _m(String name, double cm) =>
      Measurement(id: _id('m'), name: name, valueCm: cm);

  void _seed() {
    _add(
      'Zainab Bello',
      '+234 803 555 0142',
      'Prefers linen. Fittings on Saturdays.',
      MeasurementTemplate.women,
      40,
    ).sessions.add(
      _session(<String, double>{
        'shoulder': 38.5,
        'bust': 92,
        'waist': 74.5,
        'hip': 101,
      }, 6),
    );
    _add(
      'Emeka Umeh',
      '+234 810 555 0177',
      'Agbada, wedding in March.',
      MeasurementTemplate.men,
      31,
    ).sessions.add(
      _session(
        <String, double>{'shoulder': 47, 'chest': 104, 'waist': 92, 'neck': 40},
        15,
        photos: true,
        height: 181,
        weight: 84,
      ),
    );
    _add(
      'Ngozi Okafor',
      'ngozi.okafor@example.com',
      '',
      MeasurementTemplate.women,
      20,
    );
    _add('Dayo Martins', '', '', MeasurementTemplate.men, 3);
    _add('Kiki Adeyemi', '', '', MeasurementTemplate.women, 14, shared: true)
      ..share = ClientShare(
        id: _id('sh'),
        status: ShareStatus.active,
        requestedByDesigner: false,
        username: 'kiki.adeyemi',
        displayName: 'Kiki Adeyemi',
      )
      ..orders.add(
        const ClientOrder(
          id: 'req-apr-1042',
          orderNumber: 'APR-1042',
          caption: 'Ankara maxi skirt with structured waistband',
          status: 'in_progress',
        ),
      );
    _mine.addAll(<MeasurementShare>[
      const MeasurementShare(
        id: 'req-1',
        status: ShareStatus.pending,
        requestedByDesigner: true,
        username: 'amara.designs',
        displayName: 'Amara Okoye',
      ),
      const MeasurementShare(
        id: 'req-2',
        status: ShareStatus.active,
        requestedByDesigner: false,
        username: 'tunde.o',
        displayName: 'Tunde Ojo',
      ),
    ]);
  }

  _Entry _add(
    String name,
    String contact,
    String notes,
    MeasurementTemplate template,
    int daysOld, {
    bool shared = false,
  }) {
    final entry = _Entry(
      id: _id('cl'),
      name: name,
      contact: contact,
      notes: notes,
      template: template,
      shared: shared,
      createdAt: _ago(daysOld),
    );
    _book.add(entry);
    return entry;
  }

  ClientSession _session(
    Map<String, double> values,
    int daysOld, {
    bool photos = false,
    double? height,
    double? weight,
    bool fromClient = false,
  }) => ClientSession(
    id: _id('sess'),
    fromClient: fromClient,
    method: photos ? 'mediapipe_2d_v2' : 'manual',
    status: SessionStatus.complete,
    inputHeightCm: height,
    inputWeightKg: weight,
    measurements: <Measurement>[
      for (final e in values.entries) _m(e.key, e.value),
    ],
    createdAt: _ago(daysOld),
  );

  _Entry _find(String id) => _book.firstWhere(
    (e) => e.id == id,
    orElse: () => throw NotFoundError('Not found'),
  );

  /// The sessions a designer reads: their own, plus the client's shared one
  /// while the link is active.
  List<ClientSession> _sessionsOf(_Entry e) {
    final all = <ClientSession>[...e.sessions];
    final share = e.share;
    final vault = share == null ? null : _vaults[share.username];
    if (share != null && share.status == ShareStatus.active && vault != null) {
      all.add(_session(vault, 12, fromClient: true));
    }
    return all..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Client _view(_Entry e) {
    final sessions = _sessionsOf(e);
    return Client(
      id: e.id,
      name: e.name,
      contact: e.contact,
      notes: e.notes,
      template: e.template,
      shared: e.shared,
      share: e.share,
      consent: e.consent,
      measuredAt: sessions.isEmpty ? null : sessions.first.createdAt,
      sessionCount: sessions.length,
      orderCount: e.share?.status == ShareStatus.active ? e.orders.length : 0,
      createdAt: e.createdAt,
    );
  }

  ClientDetail _detail(_Entry e) {
    final sessions = _sessionsOf(e);
    return ClientDetail(
      client: _view(e),
      latest: latestOfSessions(sessions),
      sessions: sessions,
      orders: e.share?.status == ShareStatus.active
          ? List<ClientOrder>.of(e.orders)
          : const <ClientOrder>[],
    );
  }

  @override
  Future<PagedPage<Client>> clientsPage({
    String query = '',
    ClientSort sort = ClientSort.name,
    String? cursor,
  }) async {
    final q = query.trim().toLowerCase();
    final rows = <Client>[
      for (final e in _book)
        if (q.isEmpty ||
            e.name.toLowerCase().contains(q) ||
            e.contact.toLowerCase().contains(q))
          _view(e),
    ];
    int byName(Client a, Client b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    rows.sort(switch (sort) {
      ClientSort.name => byName,
      ClientSort.measured => (a, b) {
        final x = a.measuredAt;
        final y = b.measuredAt;
        if (x == null && y == null) return byName(a, b);
        if (x == null) return 1;
        if (y == null) return -1;
        return y.compareTo(x);
      },
      ClientSort.orders =>
        (a, b) => b.orderCount != a.orderCount
            ? b.orderCount.compareTo(a.orderCount)
            : byName(a, b),
      ClientSort.added => (a, b) => b.createdAt.compareTo(a.createdAt),
    });
    return pageOfList(rows, cursor);
  }

  @override
  Future<ClientDetail> client(String id) async => _detail(_find(id));

  @override
  Future<ClientDetail> create(ClientInput input) async {
    final name = input.name.trim();
    if (name.isEmpty || name.length > 80) {
      throw ApiFailure(
        'A client needs a name of up to 80 characters',
        status: 422,
        code: 'validation_failed',
      );
    }
    final entry = _add(
      name,
      input.contact.trim(),
      input.notes,
      input.template ?? MeasurementTemplate.women,
      0,
    );
    return _detail(entry);
  }

  @override
  Future<ClientDetail> update(String id, ClientInput input) async {
    final entry = _find(id);
    final name = input.name.trim();
    if (name.isEmpty) {
      throw ApiFailure(
        'A client needs a name',
        status: 422,
        code: 'validation_failed',
      );
    }
    entry
      ..name = name
      ..contact = input.contact.trim()
      ..notes = input.notes
      ..template = input.template ?? entry.template;
    return _detail(entry);
  }

  @override
  Future<void> remove(String id) async {
    _find(id);
    _book.removeWhere((e) => e.id == id);
  }

  @override
  Future<void> addManualSession(
    String id,
    Map<String, double> valuesCm, {
    double? heightCm,
    double? weightKg,
  }) async {
    _find(
      id,
    ).sessions.add(_session(valuesCm, 0, height: heightCm, weight: weightKg));
  }

  @override
  Future<ClientDetail> requestShare(String id, String username) async {
    final entry = _find(id);
    final name = username.trim().replaceFirst('@', '').toLowerCase();
    if (name.isEmpty || name == 'amara.designs') {
      throw ApiFailure(
        'No Apparule account has that username',
        status: 422,
        code: 'validation_failed',
      );
    }
    final current = entry.share;
    if (current != null &&
        (current.status == ShareStatus.active ||
            current.status == ShareStatus.pending)) {
      throw ApiFailure(
        'This client is already linked to an Apparule account',
        status: 409,
        code: 'already_linked',
      );
    }
    entry.share = ClientShare(
      id: _id('sh'),
      status: ShareStatus.pending,
      requestedByDesigner: true,
      username: name,
      displayName: '',
    );
    return _detail(entry);
  }

  @override
  Future<void> askConsent(String id, List<String> measures) async {
    final entry = _find(id);
    if (entry.contact.trim().isEmpty || measures.isEmpty) {
      throw ApiFailure(
        'Add a contact and measurements first',
        status: 422,
        code: 'validation_failed',
      );
    }
    final now = DateTime.now();
    entry.consent = ClientConsent(
      state: ConsentState.pending,
      channel: entry.contact.contains('@') ? 'email' : 'sms',
      measures: measures,
      answeredByParent: false,
      requestedAt: now,
      expiresAt: now.add(const Duration(days: 7)),
      decidedAt: null,
      withdrawnAt: null,
    );
  }

  @override
  Future<void> cancelConsent(String id) async {
    _find(id).consent = null;
  }

  @override
  Future<void> sendCopy(String id) async {
    final entry = _find(id);
    if (entry.consent != null && entry.consent!.state != ConsentState.granted) {
      throw ApiFailure(
        'Waiting for consent',
        status: 409,
        code: 'client_consent_required',
      );
    }
    if (entry.sessions.isEmpty) {
      throw ApiFailure(
        'Take measurements first',
        status: 409,
        code: 'nothing_to_send',
      );
    }
  }

  @override
  Future<void> revokeCopies(String id) async {
    _find(id);
  }

  @override
  Future<ClientDetail> stopShare(String id) async {
    final entry = _find(id);
    final share = entry.share;
    if (share == null) throw NotFoundError('Not found');
    if (share.status == ShareStatus.active ||
        share.status == ShareStatus.pending) {
      entry.share = ClientShare(
        id: share.id,
        status: ShareStatus.revoked,
        requestedByDesigner: share.requestedByDesigner,
        username: share.username,
        displayName: share.displayName,
      );
    }
    return _detail(entry);
  }

  @override
  Future<PagedPage<MeasurementShare>> mySharesPage({String? cursor}) async =>
      pageOfList(List<MeasurementShare>.of(_mine), cursor);

  MeasurementShare _set(MeasurementShare s, ShareStatus status) =>
      MeasurementShare(
        id: s.id,
        status: status,
        requestedByDesigner: s.requestedByDesigner,
        username: s.username,
        displayName: s.displayName,
      );

  int _indexOf(String id) {
    final i = _mine.indexWhere((s) => s.id == id);
    if (i < 0) throw NotFoundError('Not found');
    return i;
  }

  @override
  Future<MeasurementShare> shareWith(String designerUsername) async {
    final name = designerUsername.trim().replaceFirst('@', '').toLowerCase();
    if (name.isEmpty) {
      throw ApiFailure(
        'No designer has that username',
        status: 422,
        code: 'validation_failed',
      );
    }
    final i = _mine.indexWhere((s) => s.username == name);
    if (i >= 0) {
      _mine[i] = _set(_mine[i], ShareStatus.active);
      return _mine[i];
    }
    final share = MeasurementShare(
      id: _id('sh'),
      status: ShareStatus.active,
      requestedByDesigner: false,
      username: name,
      displayName: '',
    );
    _mine.insert(0, share);
    return share;
  }

  @override
  Future<MeasurementShare> acceptShare(String id) async {
    final i = _indexOf(id);
    _mine[i] = _set(_mine[i], ShareStatus.active);
    return _mine[i];
  }

  @override
  Future<void> revokeShare(String id) async {
    final i = _indexOf(id);
    final status = _mine[i].status;
    if (status == ShareStatus.pending) {
      _mine[i] = _set(_mine[i], ShareStatus.declined);
    } else if (status == ShareStatus.active) {
      _mine[i] = _set(_mine[i], ShareStatus.revoked);
    }
  }
}

class _Entry {
  _Entry({
    required this.id,
    required this.name,
    required this.contact,
    required this.notes,
    required this.template,
    required this.shared,
    required this.createdAt,
  });

  final String id;
  String name;
  String contact;
  String notes;
  MeasurementTemplate? template;
  final bool shared;
  final DateTime createdAt;
  ClientShare? share;
  ClientConsent? consent;
  final List<ClientSession> sessions = <ClientSession>[];
  final List<ClientOrder> orders = <ClientOrder>[];
}
