import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository_fake.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Buyer accounts and wholesale: the store profile and its check, the
/// designer's terms, the buyer's view of a collection and the inquiry threads.
abstract class WholesaleRepository {
  /// The buyer's own profile; null when the buyer role is off.
  Future<BuyerProfile?> myProfile();

  /// Turns the buyer role on and saves the store details. An account under
  /// 18 is refused with a no-access error (reason `age_band`).
  Future<BuyerProfile> saveProfile(BuyerProfile profile);

  Future<BuyerProfile> requestVerification({
    String evidenceUrl = '',
    String note = '',
  });

  Future<void> leave();

  /// The designer's own wholesale terms.
  Future<WholesaleTerms> myTerms();

  Future<WholesaleTerms> saveTerms(WholesaleTerms terms);

  /// The designer's own looks with the wholesale price on each, if any.
  Future<List<WholesaleLook>> myLooks();

  /// Prices one look for buyers.
  Future<void> saveLook(
    String postId, {
    required int priceMinor,
    required String currency,
    required int minUnits,
  });

  /// Takes a look out of the wholesale collection.
  Future<void> removeLook(String postId);

  /// A designer's collection as a buyer sees it; prices are held back until
  /// the buyer is verified.
  Future<WholesaleCollection> collection(String username);

  Future<Inquiry> startInquiry(
    String username, {
    required String subject,
    required String message,
  });

  Future<PagedPage<Inquiry>> inquiriesPage({String? cursor});

  Future<Inquiry> inquiry(String id);

  Future<Inquiry> reply(String id, String body, {WholesaleQuote? quote});

  Future<Inquiry> close(String id);

  /// Sends a bulk or multi-size order. Prices come from the designer's offer.
  /// A [BelowMinimumFailure] when a minimum is not met; a no-access error with
  /// reason `buyer_unverified` until staff verify the buyer.
  Future<WholesaleOrder> placeOrder(
    String username, {
    required List<OrderDraftLine> lines,
    String note = '',
    String? inquiryId,
  });

  /// The orders the account is a party to, as buyer or as designer.
  Future<PagedPage<WholesaleOrder>> ordersPage({
    OrderState? state,
    String? cursor,
  });

  Future<WholesaleOrder> order(String id);

  /// The designer takes the order, confirming or changing each line's unit
  /// price ([unitPrices] by line id) and naming a lead time.
  Future<WholesaleOrder> acceptOrder(
    String id, {
    String note = '',
    int? leadTimeDays,
    Map<String, int> unitPrices = const <String, int>{},
  });

  Future<WholesaleOrder> declineOrder(String id, {required String note});

  /// The buyer withdraws an order the designer has not accepted.
  Future<WholesaleOrder> cancelOrder(String id);

  Future<WholesaleOrder> fulfillOrder(String id);

  /// Asks for one look in one size to try.
  Future<SampleRequest> requestSample(
    String username, {
    required String postId,
    required String sizeLabel,
    String note = '',
  });

  Future<PagedPage<SampleRequest>> samplesPage({
    SampleState? state,
    String? cursor,
  });

  Future<SampleRequest> sample(String id);

  Future<SampleRequest> approveSample(String id, {String note = ''});

  Future<SampleRequest> declineSample(String id, {required String note});

  Future<SampleRequest> shipSample(String id, {String note = ''});

  /// The designer's line sheet as CSV text (verified buyer or the designer).
  Future<String> lineSheetCsv(String username);
}

/// Overridden per entrypoint (di.dart); a scope that sets none reads the
/// in-memory fake.
final Provider<WholesaleRepository> wholesaleRepositoryProvider =
    Provider<WholesaleRepository>((ref) => WholesaleRepositoryFake());
