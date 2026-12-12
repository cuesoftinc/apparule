import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_reload.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show AsyncNotifierProvider;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'vault_view_model.g.dart';

/// C7's ViewModel — the saved sessions, newest first. Read-only: every
/// vault MUTATION routes through the `VaultActions` façade (the audit's
/// CLASS 1 lock), whose declared fan-out re-derives this provider and
/// the C9 freshness ring together.
@riverpod
class VaultViewModel extends _$VaultViewModel {
  @override
  Future<List<MeasurementSession>> build() =>
      ref.watch(measurementRepositoryProvider).vaultSessions();
}

/// The session history list (the History sheet): the saved sessions, newest
/// first, a page at a time. A save, a correction or a delete invalidates it
/// beside [vaultViewModelProvider]; it then re-reads as many sessions as were
/// showing.
final AsyncNotifierProvider<
  VaultHistoryNotifier,
  PagedState<MeasurementSession>
>
vaultHistoryProvider =
    AsyncNotifierProvider.autoDispose<
      VaultHistoryNotifier,
      PagedState<MeasurementSession>
    >(VaultHistoryNotifier.new);

class VaultHistoryNotifier extends PagedNotifier<MeasurementSession> {
  @override
  Future<PagedState<MeasurementSession>> build() =>
      readPagesUpTo<MeasurementSession>(
        fetchPage,
        keyOf,
        keep: state.value?.items.length ?? 0,
      );

  @override
  Future<PagedPage<MeasurementSession>> fetchPage(String? cursor) =>
      ref.read(measurementRepositoryProvider).vaultSessionsPage(cursor: cursor);

  @override
  Object keyOf(MeasurementSession item) => item.id;
}
