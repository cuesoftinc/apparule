import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_reload.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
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

/// The caller's book for the search and sort on the page, a page at a time.
/// A change to the search or the sort starts again from the first page; an
/// invalidation after an edit re-reads as many clients as were showing.
final AsyncNotifierProvider<ClientListNotifier, PagedState<Client>>
clientListProvider =
    AsyncNotifierProvider.autoDispose<ClientListNotifier, PagedState<Client>>(
      ClientListNotifier.new,
    );

class ClientListNotifier extends PagedNotifier<Client> {
  String _query = '';
  ClientSort _sort = ClientSort.name;
  bool _built = false;

  @override
  Future<PagedState<Client>> build() {
    final query = ref.watch(clientQueryProvider);
    final sort = ref.watch(clientSortProvider);
    final same = _built && query == _query && sort == _sort;
    _built = true;
    _query = query;
    _sort = sort;
    return readPagesUpTo<Client>(
      fetchPage,
      keyOf,
      keep: same ? state.value?.items.length ?? 0 : 0,
    );
  }

  @override
  Future<PagedPage<Client>> fetchPage(String? cursor) => ref
      .read(clientBookRepositoryProvider)
      .clientsPage(query: _query, sort: _sort, cursor: cursor);

  @override
  Object keyOf(Client item) => item.id;
}

/// One client with their measurements, history and orders.
// ignore: specify_nonobvious_property_types, the family type is not exported.
final clientDetailProvider = FutureProvider.autoDispose
    .family<ClientDetail, String>(
      (ref, id) => ref.watch(clientBookRepositoryProvider).client(id),
    );

/// The designers that asked the caller to share, or that they share with, a
/// page at a time.
final AsyncNotifierProvider<
  MeasurementSharesNotifier,
  PagedState<MeasurementShare>
>
measurementSharesProvider =
    AsyncNotifierProvider.autoDispose<
      MeasurementSharesNotifier,
      PagedState<MeasurementShare>
    >(MeasurementSharesNotifier.new);

class MeasurementSharesNotifier extends PagedNotifier<MeasurementShare> {
  @override
  Future<PagedState<MeasurementShare>> build() =>
      readPagesUpTo<MeasurementShare>(
        fetchPage,
        keyOf,
        keep: state.value?.items.length ?? 0,
      );

  @override
  Future<PagedPage<MeasurementShare>> fetchPage(String? cursor) =>
      ref.read(clientBookRepositoryProvider).mySharesPage(cursor: cursor);

  @override
  Object keyOf(MeasurementShare item) => item.id;
}
