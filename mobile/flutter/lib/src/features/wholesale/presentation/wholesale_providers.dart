import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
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

/// Every wholesale thread the account is a party to, in pages.
class InquiriesNotifier extends PagedNotifier<Inquiry> {
  @override
  Future<PagedPage<Inquiry>> fetchPage(String? cursor) =>
      ref.read(wholesaleRepositoryProvider).inquiriesPage(cursor: cursor);

  @override
  Object keyOf(Inquiry item) => item.id;
}

final AsyncNotifierProvider<InquiriesNotifier, PagedState<Inquiry>>
inquiriesProvider =
    AsyncNotifierProvider.autoDispose<InquiriesNotifier, PagedState<Inquiry>>(
      InquiriesNotifier.new,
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

/// Every order the account is a party to, newest first, in pages.
class WholesaleOrdersNotifier extends PagedNotifier<WholesaleOrder> {
  @override
  Future<PagedPage<WholesaleOrder>> fetchPage(String? cursor) =>
      ref.read(wholesaleRepositoryProvider).ordersPage(cursor: cursor);

  @override
  Object keyOf(WholesaleOrder item) => item.id;
}

final AsyncNotifierProvider<WholesaleOrdersNotifier, PagedState<WholesaleOrder>>
wholesaleOrdersProvider =
    AsyncNotifierProvider.autoDispose<
      WholesaleOrdersNotifier,
      PagedState<WholesaleOrder>
    >(WholesaleOrdersNotifier.new);

final FutureProviderFamily<WholesaleOrder, String> wholesaleOrderProvider =
    FutureProvider.autoDispose.family<WholesaleOrder, String>(
      (ref, id) => ref.watch(wholesaleRepositoryProvider).order(id),
    );

/// Every sample request the account is a party to, in pages.
class SampleRequestsNotifier extends PagedNotifier<SampleRequest> {
  @override
  Future<PagedPage<SampleRequest>> fetchPage(String? cursor) =>
      ref.read(wholesaleRepositoryProvider).samplesPage(cursor: cursor);

  @override
  Object keyOf(SampleRequest item) => item.id;
}

final AsyncNotifierProvider<SampleRequestsNotifier, PagedState<SampleRequest>>
sampleRequestsProvider =
    AsyncNotifierProvider.autoDispose<
      SampleRequestsNotifier,
      PagedState<SampleRequest>
    >(SampleRequestsNotifier.new);

final FutureProviderFamily<SampleRequest, String> sampleRequestProvider =
    FutureProvider.autoDispose.family<SampleRequest, String>(
      (ref, id) => ref.watch(wholesaleRepositoryProvider).sample(id),
    );
