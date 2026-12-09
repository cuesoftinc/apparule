import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/fail_next_seam.dart';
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
  Future<List<Inquiry>> inquiries() async => <Inquiry>[..._inquiries];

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
}
