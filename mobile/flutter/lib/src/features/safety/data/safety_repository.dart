import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_reload.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Safety: reports, blocks and restrictions, for every area.
abstract class SafetyRepository {
  Future<void> report(
    ReportSubject subject,
    ReportReason reason, {
    String? detail,
  });

  /// Blocks [username]. [from] is the content the block was made from; the
  /// API files it with the block's staff signal (Apple guideline 1.2).
  Future<void> block(String username, {ReportSubject? from});

  Future<void> unblock(String username);

  Future<bool> isBlocked(String username);

  /// One page of the accounts the viewer blocked, newest block first.
  Future<PagedPage<BlockedAccount>> blockedPage({String? cursor});

  /// The viewer's messaging restriction, if one is active.
  Future<MessagingRestriction?> restrictionFor(String username);

  /// The viewer's own items under review, newest first.
  Future<List<ReviewItem>> underReview();

  /// The own item [id] under review. Throws `NoAccessError` for an item that
  /// is not the viewer's.
  Future<ReviewItem> reviewItem(String id);

  /// Asks a person to look at the viewer's messaging restriction again.
  Future<void> askForReview();
}

/// Overridden per entrypoint (di.dart).
final safetyRepositoryProvider = Provider<SafetyRepository>(
  (ref) => throw UnimplementedError(
    'safetyRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);

/// The Blocked Accounts list (Settings, Privacy and Consent), a page at a
/// time. A block or an unblock invalidates it; it then re-reads as many
/// pages as were showing.
final AsyncNotifierProvider<BlockedAccountsNotifier, PagedState<BlockedAccount>>
blockedAccountsProvider =
    AsyncNotifierProvider.autoDispose<
      BlockedAccountsNotifier,
      PagedState<BlockedAccount>
    >(BlockedAccountsNotifier.new);

class BlockedAccountsNotifier extends PagedNotifier<BlockedAccount> {
  @override
  Future<PagedPage<BlockedAccount>> fetchPage(String? cursor) =>
      ref.read(safetyRepositoryProvider).blockedPage(cursor: cursor);

  @override
  Object keyOf(BlockedAccount item) => item.username;

  @override
  Future<PagedState<BlockedAccount>> build() => readPagesUpTo<BlockedAccount>(
    fetchPage,
    keyOf,
    keep: state.value?.items.length ?? 0,
  );
}

/// The viewer's items under review; the own profile points at the first.
final FutureProvider<List<ReviewItem>> underReviewListProvider =
    FutureProvider.autoDispose<List<ReviewItem>>(
      (ref) => ref.watch(safetyRepositoryProvider).underReview(),
    );
