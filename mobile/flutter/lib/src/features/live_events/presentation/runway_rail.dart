import 'package:apparule/src/core/sample/sample_media.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Which Figma `Live Tile` kind a runway card draws.
enum RunwayKind { live, upcoming, replay }

/// One card of Discover's Runways and Events rail.
class RunwayCard {
  const RunwayCard({
    required this.kind,
    required this.id,
    required this.isEvent,
    required this.title,
    required this.host,
    required this.hostName,
    required this.hostAvatarAsset,
    required this.posterAsset,
    required this.meta,
  });

  final RunwayKind kind;
  final String id;

  /// An event opens the event page; a stream opens the viewer.
  final bool isEvent;
  final String title;
  final String host;
  final String hostName;
  final String hostAvatarAsset;
  final String posterAsset;

  /// The viewer count (`1.2k`) or the start stamp (`Sat 5 Dec · 7 PM`).
  final String meta;
}

/// Live and replay streams, upcoming streams, then the events that no stream
/// already covers, soonest first.
final FutureProvider<List<RunwayCard>> runwayRailProvider =
    FutureProvider.autoDispose<List<RunwayCard>>((ref) async {
      final live = ref.watch(capabilityShownProvider(Capability.live));
      final streams = shownStreams(
        await ref.watch(liveRepositoryProvider).liveNow(),
        live: live,
      );
      final events = await ref.watch(eventRepositoryProvider).events();
      final covered = <String>{
        for (final s in streams)
          if (s.eventId != null) s.eventId!,
      };
      return <RunwayCard>[
        for (final s in streams)
          RunwayCard(
            kind: switch (s.state) {
              LiveState.live => RunwayKind.live,
              LiveState.upcoming => RunwayKind.upcoming,
              _ => RunwayKind.replay,
            },
            id: s.id,
            isEvent: false,
            title: s.title,
            host: s.host,
            hostName: s.hostName,
            hostAvatarAsset: s.hostAvatarAsset,
            posterAsset: s.posterAsset,
            meta: s.state == LiveState.upcoming && s.startsAt != null
                ? formatEventStamp(s.startsAt!)
                : formatCount(s.watching),
          ),
        for (final e in events)
          if (!covered.contains(e.id))
            RunwayCard(
              kind: RunwayKind.upcoming,
              id: e.id,
              isEvent: true,
              title: e.title,
              host: e.host,
              hostName: e.hostName,
              hostAvatarAsset: sampleAvatarAsset(e.host),
              posterAsset: e.coverAsset,
              meta: formatEventStamp(e.startsAt),
            ),
      ];
    });
