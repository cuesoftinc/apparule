import 'dart:convert';
import 'dart:math';

import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A capture not yet measured (flows/vault.md §1): the accepted photos, the
/// height and the one idempotency key of the attempt. It is kept encrypted
/// on the phone until the photos are measured and the result is saved or
/// discarded, so a lost connection or a killed app never loses an accepted
/// pose.
class CaptureDraft {
  const CaptureDraft({
    this.front,
    this.side,
    this.heightCm,
    this.weightKg,
    this.idempotencyKey,
  });

  final Uint8List? front;
  final Uint8List? side;
  final double? heightCm;
  final double? weightKg;

  /// Set when the photos were first sent; every send after it reuses it, so
  /// the API answers the same session.
  final String? idempotencyKey;

  /// Both photos are in: the next open sends them again.
  bool get complete => front != null && side != null;

  bool get isEmpty => front == null && side == null;
}

/// Reads and writes the one capture draft in secure storage. Signing out
/// clears it with the token (PersistenceService.clearSessionToken).
class CaptureDraftStore {
  CaptureDraftStore(this._persistence);

  final PersistenceService _persistence;

  /// Moves on every write and clear, so a view of the draft reads it again.
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static const int _version = 1;

  Future<CaptureDraft?> read() async {
    final parts = await _persistence.readCaptureDraft();
    final meta = parts.meta;
    if (meta == null) return null;
    try {
      final json = jsonDecode(meta) as Map<String, dynamic>;
      if (json['v'] != _version) return null;
      final draft = CaptureDraft(
        front: parts.front == null ? null : base64Decode(parts.front!),
        side: parts.side == null ? null : base64Decode(parts.side!),
        heightCm: (json['height_cm'] as num?)?.toDouble(),
        weightKg: (json['weight_kg'] as num?)?.toDouble(),
        idempotencyKey: json['key'] as String?,
      );
      return draft.isEmpty ? null : draft;
    } on FormatException {
      return null;
    }
  }

  Future<void> write(CaptureDraft draft) async {
    if (draft.isEmpty) return clear();
    try {
      await _write(draft);
    } finally {
      revision.value++;
    }
  }

  Future<void> _write(CaptureDraft draft) => _persistence.writeCaptureDraft(
    meta: jsonEncode(<String, Object?>{
      'v': _version,
      'height_cm': draft.heightCm,
      'weight_kg': draft.weightKg,
      'key': draft.idempotencyKey,
    }),
    front: draft.front == null ? null : base64Encode(draft.front!),
    side: draft.side == null ? null : base64Encode(draft.side!),
  );

  Future<void> clear() async {
    try {
      await _persistence.clearCaptureDraft();
    } finally {
      revision.value++;
    }
  }
}

final Provider<CaptureDraftStore> captureDraftStoreProvider =
    Provider<CaptureDraftStore>(
      (ref) => CaptureDraftStore(ref.watch(persistenceServiceProvider)),
    );

final Random _random = Random.secure();

/// A random (version 4) UUID: one per capture attempt, and per create.
String newIdempotencyKey() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return <String>[
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}
