import 'dart:convert';

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A request not yet sent (flows/request.md): the outfit it is for, the
/// vault session picked, the notes, budget, fabric, colour, date needed and
/// delivery address typed, the step the person was on and the one
/// idempotency key of the attempt. It is kept on the phone until the order
/// is created, so a killed app never loses what was typed.
class RequestDraft {
  const RequestDraft({
    required this.postId,
    required this.idempotencyKey,
    this.sessionId,
    this.step = 0,
    this.notes = '',
    this.budget = '',
    this.fabric,
    this.colour,
    this.needBy,
    this.delivery,
  });

  factory RequestDraft.fromJson(Map<String, dynamic> json) {
    final delivery = json['delivery'] as Map<String, dynamic>?;
    return RequestDraft(
      postId: json['post_id'] as String,
      idempotencyKey: json['key'] as String,
      sessionId: json['session_id'] as String?,
      step: (json['step'] as num?)?.toInt().clamp(0, 2) ?? 0,
      notes: json['notes'] as String? ?? '',
      budget: json['budget'] as String? ?? '',
      fabric: json['fabric'] as String?,
      colour: json['colour'] as String?,
      needBy: switch (json['need_by']) {
        final String at => DateTime.tryParse(at),
        _ => null,
      },
      delivery: delivery == null
          ? null
          : DeliveryAddress(
              recipientName: delivery['recipient_name'] as String? ?? '',
              phone: delivery['phone'] as String? ?? '',
              line1: delivery['line1'] as String? ?? '',
              city: delivery['city'] as String? ?? '',
              state: delivery['state'] as String? ?? '',
              country: delivery['country'] as String? ?? '',
              postalCode: delivery['postal_code'] as String? ?? '',
            ),
    );
  }

  final String postId;

  /// Made with the draft; every send of the request carries it, so the API
  /// opens one order however often the send repeats.
  final String idempotencyKey;

  /// The vault session picked; null before one is.
  final String? sessionId;

  /// The step the person was on (0 to 2).
  final int step;
  final String notes;

  /// The budget as typed.
  final String budget;
  final String? fabric;
  final String? colour;
  final DateTime? needBy;
  final DeliveryAddress? delivery;

  RequestDraft copyWith({
    String? sessionId,
    int? step,
    bool clearSession = false,
  }) => RequestDraft(
    postId: postId,
    idempotencyKey: idempotencyKey,
    sessionId: clearSession ? null : sessionId ?? this.sessionId,
    step: step ?? this.step,
    notes: notes,
    budget: budget,
    fabric: fabric,
    colour: colour,
    needBy: needBy,
    delivery: delivery,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'post_id': postId,
    'key': idempotencyKey,
    'session_id': sessionId,
    'step': step,
    'notes': notes,
    'budget': budget,
    'fabric': fabric,
    'colour': colour,
    'need_by': needBy?.toIso8601String(),
    'delivery': delivery == null
        ? null
        : <String, Object?>{
            'recipient_name': delivery!.recipientName,
            'phone': delivery!.phone,
            'line1': delivery!.line1,
            'city': delivery!.city,
            'state': delivery!.state,
            'country': delivery!.country,
            'postal_code': delivery!.postalCode,
          },
  };
}

/// Reads and writes the one request draft in secure storage. Signing out
/// clears it with the token (PersistenceService.clearSessionToken).
class RequestDraftStore {
  RequestDraftStore(this._persistence);

  final PersistenceService _persistence;

  static const int _version = 1;

  /// The saved draft; null when none was saved or it cannot be read.
  Future<RequestDraft?> read() async {
    try {
      final raw = await _persistence.readRequestDraft();
      if (raw == null) return null;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      if (json['v'] != _version) return null;
      return RequestDraft.fromJson(json);
    } on Object {
      // A draft that cannot be read or no longer parses is no draft.
      return null;
    }
  }

  Future<void> write(RequestDraft draft) => _persistence.writeRequestDraft(
    jsonEncode(<String, Object?>{'v': _version, ...draft.toJson()}),
  );

  Future<void> clear() => _persistence.clearRequestDraft();
}

final Provider<RequestDraftStore> requestDraftStoreProvider =
    Provider<RequestDraftStore>(
      (ref) => RequestDraftStore(ref.watch(persistenceServiceProvider)),
    );
