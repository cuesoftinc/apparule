import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The book's search text and sort. They live with the page, so a new visit
/// starts from the whole book again.
final NotifierProvider<ClientQueryNotifier, String> clientQueryProvider =
    NotifierProvider.autoDispose<ClientQueryNotifier, String>(
      ClientQueryNotifier.new,
    );

class ClientQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  // ignore: use_setters_to_change_properties, a Notifier is set by a method.
  void set(String value) => state = value;
}

final NotifierProvider<ClientSortNotifier, ClientSort> clientSortProvider =
    NotifierProvider.autoDispose<ClientSortNotifier, ClientSort>(
      ClientSortNotifier.new,
    );

class ClientSortNotifier extends Notifier<ClientSort> {
  @override
  ClientSort build() => ClientSort.name;

  // ignore: use_setters_to_change_properties, a Notifier is set by a method.
  void set(ClientSort value) => state = value;
}

/// The caller's book for the search and sort on the page.
final FutureProvider<List<Client>> clientListProvider =
    FutureProvider.autoDispose<List<Client>>(
      (ref) => ref
          .watch(clientBookRepositoryProvider)
          .clients(
            query: ref.watch(clientQueryProvider),
            sort: ref.watch(clientSortProvider),
          ),
    );

/// One client with their measurements, history and orders.
// ignore: specify_nonobvious_property_types, the family type is not exported.
final clientDetailProvider = FutureProvider.autoDispose
    .family<ClientDetail, String>(
      (ref, id) => ref.watch(clientBookRepositoryProvider).client(id),
    );

/// The designers that asked the caller to share, or that they share with.
final FutureProvider<List<MeasurementShare>> measurementSharesProvider =
    FutureProvider.autoDispose<List<MeasurementShare>>(
      (ref) => ref.watch(clientBookRepositoryProvider).myShares(),
    );
