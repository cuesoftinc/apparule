import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/data/request_draft_store.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'request_view_model.g.dart';

/// What C5 orchestrates: the requested post, the vault sessions the
/// snapshot picker offers (C6/C7 integration), the §6.3 delivery
/// pre-fill from the most recent order and the draft left by an earlier
/// visit to the same post (null when none, or when it is no longer usable).
typedef RequestContext = ({
  Post post,
  List<MeasurementSession> sessions,
  DeliveryAddress? lastDelivery,
  List<String> fabrics,
  List<String> colours,
  String fabric,
  String colour,
  RequestDraft? draft,
});

/// C5's ViewModel — the one place three repositories meet (ViewModels
/// orchestrate; repositories never reference each other,
/// mobile-implementation.md §3). Submission freezes the picked vault
/// session's values into the order snapshot (order-lifecycle.md §1).
@riverpod
class RequestViewModel extends _$RequestViewModel {
  @override
  Future<RequestContext> build(String postId) async {
    final store = ref.read(requestDraftStoreProvider);
    final saved = await store.read();
    final mine = saved?.postId == postId ? saved : null;
    final Post post;
    try {
      post = await ref.watch(postRepositoryProvider).post(postId);
    } on Object catch (error) {
      // A look that is gone leaves nothing to resume: the load error shows
      // and the draft goes.
      if (mine != null && isNotFound(error)) await store.clear();
      rethrow;
    }
    final sessions = await ref
        .watch(measurementRepositoryProvider)
        .vaultSessions();
    final lastDelivery = await ref
        .watch(orderRepositoryProvider)
        .lastDeliveryAddress();
    // The fabric and colour the shopper chose in Try On, else the look's first.
    var fabric = '';
    var colour = '';
    var fabrics = <String>[];
    var colours = <String>[];
    try {
      final look = await ref.watch(tryOnRepositoryProvider).look(postId);
      fabrics = <String>[for (final f in look.fabrics) f.name];
      colours = <String>[for (final c in look.colours) c.name];
      fabric =
          look.fabrics
              .where((f) => f.id == look.initialFabricId)
              .firstOrNull
              ?.name ??
          '';
      colour =
          look.colours
              .where((c) => c.id == look.initialColourId)
              .firstOrNull
              ?.name ??
          '';
    } on Object {
      // A look with no options takes none.
    }
    // A picked session that left the vault is not offered again: the draft
    // returns to the picker, which preselects the newest one.
    final sessionKept =
        mine?.sessionId == null ||
        sessions.any((session) => session.id == mine!.sessionId);
    return (
      post: post,
      sessions: sessions,
      lastDelivery: lastDelivery,
      fabrics: fabrics,
      colours: colours,
      fabric: fabric,
      colour: colour,
      draft: sessionKept ? mine : mine?.copyWith(clearSession: true, step: 0),
    );
  }

  /// Submits the request; returns the created order (status `requested`,
  /// snapshot frozen) for the success screen's "View order".
  Future<Order> submit({
    required MeasurementSession session,
    required DeliveryAddress delivery,
    String? fabric,
    String? colour,
    String notes = '',
    int? budgetCents,
    DateTime? targetDate,
    String? fabricId,
    String? colourId,
    String? idempotencyKey,
  }) async {
    final context = await future;
    final post = context.post;
    final order = await ref
        .read(orderRepositoryProvider)
        .submitRequest(
          post: OrderPostSummary(
            id: post.id,
            // The web seed's short-caption idiom: orders carry the caption's
            // leading clause.
            caption: post.caption.split(' — ').first,
            thumbUrl: post.media.first.url,
          ),
          designer: OrderParty(
            id: post.designer.id,
            username: post.designer.username,
            avatarUrl: post.designer.avatarUrl,
          ),
          // The frozen copy — name/value pairs only, exactly what the web
          // store snapshots (later vault changes never mutate the order).
          snapshot: OrderSnapshot(
            method: session.method,
            measuredAt: session.createdAt,
            measurements: <SnapshotMeasurement>[
              for (final measurement in session.measurements)
                SnapshotMeasurement(
                  name: measurement.name,
                  valueCm: measurement.valueCm,
                ),
            ],
          ),
          delivery: delivery,
          sessionId: session.id,
          fabric: fabric ?? context.fabric,
          colour: colour ?? context.colour,
          notes: notes,
          budgetCents: budgetCents,
          targetDate: targetDate,
          fabricId: fabricId,
          colourId: colourId,
          idempotencyKey: idempotencyKey,
        );
    try {
      await ref.read(requestDraftStoreProvider).clear();
    } on Object {
      // The order exists; a draft left behind is no reason to fail the send.
    }
    ref.invalidate(ordersViewModelProvider);
    return order;
  }
}
