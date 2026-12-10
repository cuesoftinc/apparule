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

  Future<List<Inquiry>> inquiries();

  Future<Inquiry> inquiry(String id);

  Future<Inquiry> reply(String id, String body, {WholesaleQuote? quote});

  Future<Inquiry> close(String id);
}

/// Overridden per entrypoint (di.dart); a scope that sets none reads the
/// in-memory fake.
final Provider<WholesaleRepository> wholesaleRepositoryProvider =
    Provider<WholesaleRepository>((ref) => WholesaleRepositoryFake());
