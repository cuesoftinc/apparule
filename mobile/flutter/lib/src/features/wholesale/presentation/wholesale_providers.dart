import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// The signed-in buyer's profile; null when the buyer role is off.
final FutureProvider<BuyerProfile?> myBuyerProvider =
    FutureProvider.autoDispose<BuyerProfile?>(
      (ref) => ref.watch(wholesaleRepositoryProvider).myProfile(),
    );

final FutureProvider<WholesaleTerms> myWholesaleTermsProvider =
    FutureProvider.autoDispose<WholesaleTerms>(
      (ref) => ref.watch(wholesaleRepositoryProvider).myTerms(),
    );

final FutureProviderFamily<WholesaleCollection, String>
wholesaleCollectionProvider = FutureProvider.autoDispose
    .family<WholesaleCollection, String>(
      (ref, username) =>
          ref.watch(wholesaleRepositoryProvider).collection(username),
    );

final FutureProvider<List<Inquiry>> inquiriesProvider =
    FutureProvider.autoDispose<List<Inquiry>>(
      (ref) => ref.watch(wholesaleRepositoryProvider).inquiries(),
    );

final FutureProviderFamily<Inquiry, String> inquiryProvider = FutureProvider
    .autoDispose
    .family<Inquiry, String>(
      (ref, id) => ref.watch(wholesaleRepositoryProvider).inquiry(id),
    );

final FutureProvider<List<WholesaleLook>> myWholesaleLooksProvider =
    FutureProvider.autoDispose<List<WholesaleLook>>(
      (ref) => ref.watch(wholesaleRepositoryProvider).myLooks(),
    );
