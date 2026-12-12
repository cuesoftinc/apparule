import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/blocked_accounts_screen.dart';
import 'package:flutter/material.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/paged_list_harness.dart';
import '../../../../helpers/pump_app.dart';

/// 45 blocked accounts, newest first, served 20 at a time.
class _Blocked extends SafetyRepositoryFake {
  _Blocked(this.source);

  final PagedSource source;

  static final List<BlockedAccount> accounts = <BlockedAccount>[
    for (var i = 0; i < 45; i++)
      BlockedAccount(
        username: 'blocked$i',
        displayName: 'Blocked $i',
        blockedAt: DateTime.utc(2026, 12).subtract(Duration(hours: i)),
      ),
  ];

  @override
  Future<PagedPage<BlockedAccount>> blockedPage({String? cursor}) =>
      source.serve(accounts, cursor);
}

void main() {
  pagedListTests(
    list: 'the blocked accounts list',
    newSource: PagedSource.new,
    rowText: (i) => '@blocked$i',
    open: (tester, source) async {
      tester.view
        ..physicalSize = const Size(390, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        const BlockedAccountsScreen(),
        safetyRepository: _Blocked(source),
        reducedMotion: true,
      );
      await settle(tester);
    },
  );
}
