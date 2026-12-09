import 'dart:convert';

import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:flutter/painting.dart' show Rect;
import 'package:share_plus/share_plus.dart';

/// Hands the event's iCalendar file to the share sheet, whose Calendar entry
/// adds it to the person's calendar.
Future<void> shareEventCalendar(
  EventRepository events,
  Event event, {
  Rect? origin,
}) async {
  final text = await events.calendar(event.id);
  await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[
        XFile.fromData(
          utf8.encode(text),
          mimeType: 'text/calendar',
          name: 'event.ics',
        ),
      ],
      fileNameOverrides: const <String>['event.ics'],
      title: event.title,
      sharePositionOrigin: origin,
    ),
  );
}
