import 'package:flutter/foundation.dart';

/// Who may watch a live: everyone, or ticket holders, the host and staff.
enum LiveAccess { free, ticketed }

/// How a crowded room narrows: the chat's mode and how often it is read.
enum LiveChatMode { open, followers, closed }

enum LiveLoadLevel { normal, busy, heavy, overflow }

/// The room's degrade state; a room with no load reads as [LiveLoad.normal].
@immutable
class LiveLoad {
  const LiveLoad({
    this.level = LiveLoadLevel.normal,
    this.chat = LiveChatMode.open,
    this.pollCommentsMs = 3000,
    this.slowModeS = 3,
  });

  static const LiveLoad normal = LiveLoad();

  final LiveLoadLevel level;
  final LiveChatMode chat;
  final int pollCommentsMs;
  final int slowModeS;

  bool get crowded => level != LiveLoadLevel.normal;
}

/// One look of a show's running order.
@immutable
class LiveLook {
  const LiveLook({
    required this.id,
    required this.postId,
    required this.caption,
    required this.designerName,
    this.coverUrl,
    this.priceMinor,
    this.currency,
    this.current = false,
  });

  final String id;
  final String postId;
  final String caption;
  final String designerName;
  final String? coverUrl;
  final int? priceMinor;
  final String? currency;

  /// On the runway now.
  final bool current;

  /// Order This is offered only for a look with a price.
  bool get orderable => priceMinor != null;
}

enum HighlightStatus { requested, ready, posting, posted, failed }

/// A clip of a show: the host's, or picked from how the room reacted.
@immutable
class LiveHighlight {
  const LiveHighlight({
    required this.id,
    required this.startS,
    required this.endS,
    required this.status,
    this.automatic = false,
    this.caption = '',
  });

  final String id;
  final int startS;
  final int endS;
  final HighlightStatus status;
  final bool automatic;
  final String caption;
}
