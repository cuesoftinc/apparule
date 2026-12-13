import 'package:freezed_annotation/freezed_annotation.dart';

part 'thread_message.freezed.dart';

/// One order-thread message (SOC-005; web `ThreadMessage` parity).
/// Attachments are images only; no payment links in threads
/// (order-lifecycle.md §5); a message carries up to ten, in order.
@freezed
abstract class ThreadMessage with _$ThreadMessage {
  const factory ThreadMessage({
    required String id,
    required String orderId,
    required String authorId,
    required String body,
    required DateTime createdAt,

    /// Whether the signed-in viewer authored it (drives bubble side).
    required bool own,

    /// The message's photos, in order (a device or bundled path while it is
    /// sending, the signed media URL once the API has it).
    @Default(<String>[]) List<String> imageUrls,
  }) = _ThreadMessage;
}
