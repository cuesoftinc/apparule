import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';

/// In-memory buyers and wholesale: adults only, prices held back until the
/// buyer is verified, and threads that close.
class WholesaleRepositoryFake with FailNextSeam implements WholesaleRepository {
  WholesaleRepositoryFake({
    this._profile,
    bool Function()? isAdult,
    this.designerName = 'Adaora Studio',
  }) : _isAdult = isAdult ?? (() => true);

  final String designerName;
  BuyerProfile? _profile;
  final bool Function() _isAdult;
  WholesaleTerms _terms = const WholesaleTerms();
  final List<Inquiry> _inquiries = <Inquiry>[];
  int _next = 1;

  @override
  Future<BuyerProfile?> myProfile() async => _profile;

  @override
  Future<BuyerProfile> saveProfile(BuyerProfile profile) async {
    maybeFailNext();
    if (!_isAdult()) {
      throw NoAccessError(
        'Buyer accounts are for 18 and over',
        reason: 'age_band',
      );
    }
    final current = _profile;
    final keepsBadge =
        current != null &&
        current.verification.badge &&
        current.storeName == profile.storeName &&
        current.website == profile.website;
    return _profile = BuyerProfile(
      storeName: profile.storeName,
      storeType: profile.storeType,
      city: profile.city,
      country: profile.country,
      website: profile.website,
      about: profile.about,
      verification: keepsBadge || current == null
          ? (current?.verification ?? const Verification())
          : const Verification(),
    );
  }

  @override
  Future<BuyerProfile> requestVerification({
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
    return _profile = BuyerProfile(
      storeName: current.storeName,
      storeType: current.storeType,
      city: current.city,
      country: current.country,
      website: current.website,
      about: current.about,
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
  Future<WholesaleTerms> myTerms() async => _terms;

  @override
  Future<WholesaleTerms> saveTerms(WholesaleTerms terms) async {
    maybeFailNext();
    return _terms = terms;
  }

  final Map<String, WholesaleLook> _myLooks = <String, WholesaleLook>{
    'look-1': const WholesaleLook(
      postId: 'look-1',
      caption: 'Ivory mermaid gown',
      currency: 'NGN',
      minUnits: 3,
    ),
  };

  @override
  Future<List<WholesaleLook>> myLooks() async => <WholesaleLook>[
    ..._myLooks.values,
  ];

  @override
  Future<void> saveLook(
    String postId, {
    required int priceMinor,
    required String currency,
    required int minUnits,
  }) async {
    maybeFailNext();
    final old = _myLooks[postId];
    _myLooks[postId] = WholesaleLook(
      postId: postId,
      caption: old?.caption ?? '',
      currency: currency,
      minUnits: minUnits,
      priceMinor: priceMinor,
    );
  }

  @override
  Future<void> removeLook(String postId) async {
    maybeFailNext();
    final old = _myLooks[postId];
    if (old == null) return;
    _myLooks[postId] = WholesaleLook(
      postId: postId,
      caption: old.caption,
      currency: old.currency,
      minUnits: old.minUnits,
    );
  }

  @override
  Future<WholesaleCollection> collection(String username) async {
    if (_profile == null) {
      throw NoAccessError(
        'Turn on the buyer role first',
        reason: 'buyer_required',
      );
    }
    final locked = !_profile!.verification.badge;
    return WholesaleCollection(
      designerName: designerName,
      terms: _terms,
      pricesLocked: locked,
      looks: <WholesaleLook>[
        WholesaleLook(
          postId: 'look-1',
          caption: 'Ivory mermaid gown',
          currency: 'NGN',
          minUnits: 3,
          priceMinor: locked ? null : 4500000,
        ),
      ],
    );
  }

  Inquiry _make(Inquiry base, {bool? open, List<InquiryMessage>? messages}) =>
      Inquiry(
        id: base.id,
        subject: base.subject,
        open: open ?? base.open,
        asDesigner: base.asDesigner,
        buyerId: base.buyerId,
        buyerName: base.buyerName,
        storeName: base.storeName,
        designerName: base.designerName,
        buyerVerified: base.buyerVerified,
        lastMessage: messages?.last.body ?? base.lastMessage,
        lastMessageAt: messages?.last.createdAt ?? base.lastMessageAt,
        messages: messages ?? base.messages,
      );

  @override
  Future<Inquiry> startInquiry(
    String username, {
    required String subject,
    required String message,
  }) async {
    maybeFailNext();
    if (_profile == null) {
      throw NoAccessError(
        'Turn on the buyer role first',
        reason: 'buyer_required',
      );
    }
    final now = DateTime.now();
    final inquiry = Inquiry(
      id: 'inq-${_next++}',
      subject: subject,
      open: true,
      asDesigner: false,
      buyerId: 'me',
      buyerName: 'You',
      storeName: _profile!.storeName,
      designerName: designerName,
      buyerVerified: _profile!.verification.badge,
      lastMessage: message,
      lastMessageAt: now,
      messages: <InquiryMessage>[
        InquiryMessage(
          id: 'm-${_next++}',
          senderId: 'me',
          body: message,
          createdAt: now,
        ),
      ],
    );
    _inquiries.insert(0, inquiry);
    return inquiry;
  }

  @override
  Future<PagedPage<Inquiry>> inquiriesPage({String? cursor}) async =>
      pageOfList(<Inquiry>[..._inquiries], cursor);

  @override
  Future<Inquiry> inquiry(String id) async =>
      _inquiries.firstWhere((i) => i.id == id);

  @override
  Future<Inquiry> reply(String id, String body, {WholesaleQuote? quote}) async {
    maybeFailNext();
    final index = _inquiries.indexWhere((i) => i.id == id);
    final current = _inquiries[index];
    if (!current.open) {
      throw ApiFailure(
        'This inquiry is closed',
        status: 409,
        code: 'inquiry_closed',
      );
    }
    final message = InquiryMessage(
      id: 'm-${_next++}',
      senderId: current.asDesigner ? 'designer' : 'me',
      body: body,
      createdAt: DateTime.now(),
      quote: quote,
    );
    return _inquiries[index] = _make(
      current,
      messages: <InquiryMessage>[...current.messages, message],
    );
  }

  @override
  Future<Inquiry> close(String id) async {
    maybeFailNext();
    final index = _inquiries.indexWhere((i) => i.id == id);
    return _inquiries[index] = _make(_inquiries[index], open: false);
  }

  // -- Orders and samples ---------------------------------------------------

  /// One incoming order and one incoming sample request, so the designer's
  /// screens have something to act on, plus an order the account sent.
  final List<WholesaleOrder> _orders = <WholesaleOrder>[
    WholesaleOrder(
      id: 'ord-in-1',
      state: OrderState.requested,
      asDesigner: true,
      buyer: const AccountRef(
        id: 'acc-akosua',
        username: 'akosua.b',
        displayName: 'Akosua Boateng',
        buyerVerified: true,
      ),
      designer: const AccountRef(
        id: 'acc-me',
        username: 'maisonadaora',
        displayName: 'Maison Adaora',
      ),
      storeName: 'Maison Nova Boutique',
      currency: 'NGN',
      note: 'Please pack the sizes separately',
      totalUnits: 5,
      totalMinor: 22500000,
      lines: const <OrderLine>[
        OrderLine(
          id: 'line-in-1',
          postId: 'look-1',
          caption: 'Ivory mermaid gown',
          sizeLabel: 'M',
          quantity: 3,
          unitPriceMinor: 4500000,
        ),
        OrderLine(
          id: 'line-in-2',
          postId: 'look-1',
          caption: 'Ivory mermaid gown',
          sizeLabel: 'L',
          quantity: 2,
          unitPriceMinor: 4500000,
        ),
      ],
      createdAt: DateTime.utc(2026, 12, 9, 10),
    ),
  ];

  final List<SampleRequest> _samples = <SampleRequest>[
    SampleRequest(
      id: 'smp-in-1',
      state: SampleState.requested,
      asDesigner: true,
      buyer: const AccountRef(
        id: 'acc-akosua',
        username: 'akosua.b',
        displayName: 'Akosua Boateng',
        buyerVerified: true,
      ),
      designer: const AccountRef(
        id: 'acc-me',
        username: 'maisonadaora',
        displayName: 'Maison Adaora',
      ),
      storeName: 'Maison Nova Boutique',
      postId: 'look-1',
      caption: 'Ivory mermaid gown',
      sizeLabel: 'S',
      note: 'For our window display',
      createdAt: DateTime.utc(2026, 12, 9, 11),
    ),
  ];

  static const AccountRef _me = AccountRef(
    id: 'me',
    username: 'me',
    displayName: 'You',
  );

  void _requireVerifiedBuyer() {
    final profile = _profile;
    if (profile == null) {
      throw NoAccessError(
        'Turn on the buyer role first',
        reason: 'buyer_required',
      );
    }
    if (!profile.verification.badge) {
      throw NoAccessError(
        'Staff must verify your buyer account first',
        reason: 'buyer_unverified',
      );
    }
  }

  @override
  Future<WholesaleOrder> placeOrder(
    String username, {
    required List<OrderDraftLine> lines,
    String note = '',
    String? inquiryId,
  }) async {
    maybeFailNext();
    _requireVerifiedBuyer();
    final collection = await this.collection(username);
    final merged = <String, OrderLine>{};
    final unitsByPost = <String, int>{};
    var total = 0;
    var value = 0;
    var currency = '';
    for (final line in lines) {
      final look = collection.looks.firstWhere(
        (l) => l.postId == line.postId && l.priceMinor != null,
        orElse: () => throw ApiFailure(
          'Not offered wholesale',
          status: 422,
          code: 'validation_failed',
        ),
      );
      currency = look.currency;
      final key = '${line.postId}:${line.sizeLabel}';
      final old = merged[key];
      merged[key] = OrderLine(
        id: old?.id ?? 'line-${_next++}',
        postId: look.postId,
        caption: look.caption,
        sizeLabel: line.sizeLabel,
        quantity: (old?.quantity ?? 0) + line.quantity,
        unitPriceMinor: look.priceMinor!,
      );
      unitsByPost[look.postId] =
          (unitsByPost[look.postId] ?? 0) + line.quantity;
      total += line.quantity;
      value += line.quantity * look.priceMinor!;
    }
    for (final look in collection.looks) {
      final units = unitsByPost[look.postId];
      if (units != null && units < look.minUnits) {
        throw BelowMinimumFailure(
          'This look needs at least ${look.minUnits} pieces',
          postId: look.postId,
          minUnits: look.minUnits,
        );
      }
    }
    final terms = collection.terms;
    if (total < terms.minOrderUnits ||
        (terms.minOrderMinor != null && value < terms.minOrderMinor!)) {
      throw BelowMinimumFailure(
        'The order is under the minimum',
        minOrderUnits: terms.minOrderUnits,
        minOrderMinor: terms.minOrderMinor,
        totalUnits: total,
        totalMinor: value,
      );
    }
    final order = WholesaleOrder(
      id: 'ord-${_next++}',
      state: OrderState.requested,
      asDesigner: false,
      buyer: _me,
      designer: AccountRef(
        id: 'acc-designer',
        username: username,
        displayName: designerName,
      ),
      storeName: _profile!.storeName,
      inquiryId: inquiryId,
      currency: currency,
      note: note,
      totalUnits: total,
      totalMinor: value,
      lines: merged.values.toList(),
      createdAt: DateTime.now(),
    );
    _orders.insert(0, order);
    return order;
  }

  @override
  Future<PagedPage<WholesaleOrder>> ordersPage({
    OrderState? state,
    String? cursor,
  }) async => pageOfList(<WholesaleOrder>[
    for (final order in _orders)
      if (state == null || order.state == state) order,
  ], cursor);

  @override
  Future<WholesaleOrder> order(String id) async {
    final found = _orders.where((o) => o.id == id);
    if (found.isEmpty) throw NotFoundError('No such order');
    return found.first;
  }

  WholesaleOrder _moved(
    String id, {
    required OrderState from,
    required OrderState to,
    required bool designerSide,
    String decisionNote = '',
    int? leadTimeDays,
    Map<String, int> unitPrices = const <String, int>{},
  }) {
    maybeFailNext();
    final index = _orders.indexWhere((o) => o.id == id);
    if (index < 0) throw NotFoundError('No such order');
    final old = _orders[index];
    if (old.asDesigner != designerSide) {
      throw NoAccessError(
        'Not yours to change',
        reason: designerSide ? 'designer_only' : 'buyer_only',
      );
    }
    if (old.state != from) {
      throw ApiFailure('Wrong state', status: 409, code: 'order_state');
    }
    final lines = <OrderLine>[
      for (final line in old.lines)
        OrderLine(
          id: line.id,
          postId: line.postId,
          caption: line.caption,
          sizeLabel: line.sizeLabel,
          quantity: line.quantity,
          unitPriceMinor: line.unitPriceMinor,
          acceptedUnitPriceMinor: to == OrderState.accepted
              ? unitPrices[line.id] ?? line.unitPriceMinor
              : line.acceptedUnitPriceMinor,
        ),
    ];
    final now = DateTime.now();
    return _orders[index] = WholesaleOrder(
      id: old.id,
      state: to,
      asDesigner: old.asDesigner,
      buyer: old.buyer,
      designer: old.designer,
      storeName: old.storeName,
      inquiryId: old.inquiryId,
      currency: old.currency,
      note: old.note,
      decisionNote: decisionNote.isEmpty ? old.decisionNote : decisionNote,
      leadTimeDays: leadTimeDays ?? old.leadTimeDays,
      totalUnits: old.totalUnits,
      totalMinor: lines.fold(0, (sum, line) => sum + line.totalMinor),
      lines: lines,
      createdAt: old.createdAt,
      decidedAt: to == OrderState.accepted || to == OrderState.declined
          ? now
          : old.decidedAt,
      fulfilledAt: to == OrderState.fulfilled ? now : old.fulfilledAt,
      cancelledAt: to == OrderState.cancelled ? now : old.cancelledAt,
    );
  }

  @override
  Future<WholesaleOrder> acceptOrder(
    String id, {
    String note = '',
    int? leadTimeDays,
    Map<String, int> unitPrices = const <String, int>{},
  }) async => _moved(
    id,
    from: OrderState.requested,
    to: OrderState.accepted,
    designerSide: true,
    decisionNote: note,
    leadTimeDays: leadTimeDays,
    unitPrices: unitPrices,
  );

  @override
  Future<WholesaleOrder> declineOrder(String id, {required String note}) async {
    if (note.trim().isEmpty) {
      maybeFailNext();
      throw ApiFailure('Say why', status: 422, code: 'validation_failed');
    }
    return _moved(
      id,
      from: OrderState.requested,
      to: OrderState.declined,
      designerSide: true,
      decisionNote: note,
    );
  }

  @override
  Future<WholesaleOrder> cancelOrder(String id) async => _moved(
    id,
    from: OrderState.requested,
    to: OrderState.cancelled,
    designerSide: false,
  );

  @override
  Future<WholesaleOrder> fulfillOrder(String id) async => _moved(
    id,
    from: OrderState.accepted,
    to: OrderState.fulfilled,
    designerSide: true,
  );

  @override
  Future<SampleRequest> requestSample(
    String username, {
    required String postId,
    required String sizeLabel,
    String note = '',
  }) async {
    maybeFailNext();
    _requireVerifiedBuyer();
    final collection = await this.collection(username);
    final look = collection.looks.firstWhere(
      (l) => l.postId == postId,
      orElse: () => throw ApiFailure(
        'Not offered wholesale',
        status: 422,
        code: 'validation_failed',
      ),
    );
    final sample = SampleRequest(
      id: 'smp-${_next++}',
      state: SampleState.requested,
      asDesigner: false,
      buyer: _me,
      designer: AccountRef(
        id: 'acc-designer',
        username: username,
        displayName: designerName,
      ),
      storeName: _profile!.storeName,
      postId: look.postId,
      caption: look.caption,
      sizeLabel: sizeLabel,
      note: note,
      createdAt: DateTime.now(),
    );
    _samples.insert(0, sample);
    return sample;
  }

  @override
  Future<PagedPage<SampleRequest>> samplesPage({
    SampleState? state,
    String? cursor,
  }) async => pageOfList(<SampleRequest>[
    for (final sample in _samples)
      if (state == null || sample.state == state) sample,
  ], cursor);

  @override
  Future<SampleRequest> sample(String id) async {
    final found = _samples.where((s) => s.id == id);
    if (found.isEmpty) throw NotFoundError('No such sample request');
    return found.first;
  }

  SampleRequest _sampleMoved(
    String id, {
    required Set<SampleState> from,
    required SampleState to,
    required String note,
  }) {
    maybeFailNext();
    final index = _samples.indexWhere((s) => s.id == id);
    if (index < 0) throw NotFoundError('No such sample request');
    final old = _samples[index];
    if (!old.asDesigner) {
      throw NoAccessError('Not yours to change', reason: 'designer_only');
    }
    if (!from.contains(old.state)) {
      throw ApiFailure('Wrong state', status: 409, code: 'sample_state');
    }
    final now = DateTime.now();
    return _samples[index] = SampleRequest(
      id: old.id,
      state: to,
      asDesigner: old.asDesigner,
      buyer: old.buyer,
      designer: old.designer,
      storeName: old.storeName,
      postId: old.postId,
      caption: old.caption,
      imageUrl: old.imageUrl,
      sizeLabel: old.sizeLabel,
      note: old.note,
      decisionNote: note.isEmpty ? old.decisionNote : note,
      createdAt: old.createdAt,
      decidedAt: to == SampleState.shipped ? old.decidedAt : now,
      shippedAt: to == SampleState.shipped ? now : old.shippedAt,
    );
  }

  @override
  Future<SampleRequest> approveSample(String id, {String note = ''}) async =>
      _sampleMoved(
        id,
        from: <SampleState>{SampleState.requested},
        to: SampleState.approved,
        note: note,
      );

  @override
  Future<SampleRequest> declineSample(String id, {required String note}) async {
    if (note.trim().isEmpty) {
      maybeFailNext();
      throw ApiFailure('Say why', status: 422, code: 'validation_failed');
    }
    return _sampleMoved(
      id,
      from: <SampleState>{SampleState.requested},
      to: SampleState.declined,
      note: note,
    );
  }

  @override
  Future<SampleRequest> shipSample(String id, {String note = ''}) async =>
      _sampleMoved(
        id,
        from: <SampleState>{SampleState.approved},
        to: SampleState.shipped,
        note: note,
      );

  @override
  Future<String> lineSheetCsv(String username) async {
    _requireVerifiedBuyer();
    final collection = await this.collection(username);
    final rows = <String>[
      'Look,Caption,Wholesale Price,Currency,Minimum Units',
      for (final look in collection.looks)
        <String>[
          look.postId,
          look.caption,
          '${(look.priceMinor ?? 0) / 100}',
          look.currency,
          '${look.minUnits}',
        ].join(','),
    ];
    return '${rows.join('\n')}\n';
  }
}
