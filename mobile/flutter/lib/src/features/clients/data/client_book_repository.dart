import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The designer's client book and a client's own measurement shares.
abstract class ClientBookRepository {
  /// One page of the caller's book, searched by name or contact and sorted
  /// by [sort].
  Future<PagedPage<Client>> clientsPage({
    String query = '',
    ClientSort sort = ClientSort.name,
    String? cursor,
  });

  Future<ClientDetail> client(String id);

  Future<ClientDetail> create(ClientInput input);

  Future<ClientDetail> update(String id, ClientInput input);

  Future<void> remove(String id);

  /// Tape values typed by hand for a client, saved at once.
  Future<void> addManualSession(
    String id,
    Map<String, double> valuesCm, {
    double? heightCm,
    double? weightKg,
  });

  /// The designer asks an Apparule account to share its measurements.
  Future<ClientDetail> requestShare(String id, String username);

  Future<ClientDetail> stopShare(String id);

  /// Emails or texts the client their newest measurements, with a link that
  /// opens without an account. The designer confirms the client agreed.
  Future<void> sendCopy(String id);

  /// Sends the client a consent link (they need no account) naming the
  /// measurements it will cover; the API picks email or text from the contact.
  Future<void> askConsent(String id, List<String> measures);

  /// Cancels a consent link nobody answered.
  Future<void> cancelConsent(String id);

  /// Stops every link already sent for the client: they no longer show the
  /// measurements.
  Future<void> revokeCopies(String id);

  /// One page of the client's side: the shares naming them.
  Future<PagedPage<MeasurementShare>> mySharesPage({String? cursor});

  Future<MeasurementShare> shareWith(String designerUsername);

  Future<MeasurementShare> acceptShare(String id);

  /// Declines a request or stops sharing.
  Future<void> revokeShare(String id);
}

/// A capture or typed entry a designer takes for a client: the capture flow
/// reads it to send the session to the client's book (R21).
class ClientTarget {
  const ClientTarget({
    required this.clientId,
    required this.name,
    required this.template,
  });

  final String clientId;
  final String name;
  final MeasurementTemplate template;

  /// The first word of the name: what the capture screens call the client.
  String get firstName {
    final words = name.trim().split(RegExp(r'\s+'));
    return words.first.isEmpty ? name : words.first;
  }
}

/// Set by the client's page while a capture or tape entry for them is open.
final NotifierProvider<ClientTargetNotifier, ClientTarget?>
clientTargetProvider = NotifierProvider<ClientTargetNotifier, ClientTarget?>(
  ClientTargetNotifier.new,
);

class ClientTargetNotifier extends Notifier<ClientTarget?> {
  @override
  ClientTarget? build() => null;

  // ignore: use_setters_to_change_properties, a Notifier is set by a method.
  void set(ClientTarget? target) => state = target;
}

/// Overridden per entrypoint (di.dart): the API, or the fake on dev.
final Provider<ClientBookRepository> clientBookRepositoryProvider =
    Provider<ClientBookRepository>(
      (ref) => throw UnimplementedError(
        'clientBookRepositoryProvider is overridden by '
        'fakeRepositoryOverrides',
      ),
    );
