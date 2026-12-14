import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:flutter/material.dart'
    show Builder, Scaffold, Size, Text, TextButton;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/paged_list_harness.dart';
import '../../../../helpers/pump_app.dart';

final DateTime _first = DateTime.utc(2026, 12, 1, 12);

/// 45 saved sessions, one a day, newest first, served 20 at a time.
class _Sessions extends MeasurementRepositoryFake {
  _Sessions(this.source) : super(processingDelay: Duration.zero);

  final PagedSource source;

  @override
  Future<PagedPage<MeasurementSession>> vaultSessionsPage({
    String? cursor,
  }) async {
    final seed = (await super.vaultSessions()).first;
    return source.serve(<MeasurementSession>[
      for (var i = 0; i < 45; i++)
        seed.copyWith(
          id: 'session-$i',
          createdAt: _first.subtract(Duration(days: i)),
        ),
    ], cursor);
  }
}

void main() {
  pagedListTests(
    list: 'the session history',
    newSource: PagedSource.new,
    pulls: false,
    rowText: (i) => formatMonthDayYear(_first.subtract(Duration(days: i))),
    open: (tester, source) async {
      tester.view
        ..physicalSize = const Size(390, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSessionsSheet(context),
              child: const Text('History'),
            ),
          ),
        ),
        measurementRepository: _Sessions(source),
        reducedMotion: true,
      );
      await tester.tap(find.text('History'));
      await settle(tester);
    },
  );
}
