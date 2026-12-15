import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One purpose, one component: each test names a shared part and fails when
/// a screen draws its own copy of it again.
List<File> _libFiles() {
  final files = Directory('lib/src')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'))
      .toList();
  expect(files, isNotEmpty);
  return files;
}

String _rel(File f) => f.path.substring('lib/src/'.length);

void main() {
  test(
    'confirm sheets are ConfirmSheet, never a hand-built destructive pair',
    () {
      const busyForms = <String>{
        'core/ui/confirm_sheet.dart',
        'features/safety/presentation/safety_sheets.dart',
        'features/profile/presentation/delete_confirm_screen.dart',
      };
      final found = <String>[];
      for (final file in _libFiles()) {
        final rel = _rel(file);
        if (busyForms.contains(rel)) continue;
        final s = file.readAsStringSync();
        if (s.contains('ButtonKind.destructive') &&
            s.contains('pop(true)') &&
            s.contains('pop(false)')) {
          found.add(rel);
        }
      }
      expect(found, isEmpty, reason: 'use showConfirmSheet / ConfirmSheet');
    },
  );

  test('error and empty states are StateMessage, never a second class', () {
    final found = <String>[];
    final own = RegExp(r'class (ErrorState|AppLoadFailed|FitStateMessage)\b');
    for (final file in _libFiles()) {
      if (own.hasMatch(file.readAsStringSync())) found.add(_rel(file));
    }
    expect(
      found,
      isEmpty,
      reason: 'use StateMessage / StateMessage.loadFailed',
    );
  });

  test('people rows are PersonRow, never a parallel row class', () {
    _expectNoClass(
      RegExp(r'class (UserRow|MemberRow|ViewerRow)\b'),
      'use PersonRow with a trailing slot',
    );
  });

  test(
    'flat-list skeletons are AppFlatRowSkeleton and AppSectionHeadSkeleton',
    () {
      _expectNoClass(
        RegExp(
          r'class (SkeletonFlatRows?|SectionHeadSkeleton|LiveSectionHeadSkeleton|_FlatRowSkeleton)\b',
        ),
        'use AppFlatRowSkeleton / AppSectionHeadSkeleton / AppFlatSkeleton',
      );
    },
  );

  test('list rows are AppFlatRow, switch rows are AppFlatRow.toggle', () {
    _expectNoClass(
      RegExp(r'class (AdListRow|AdSummaryRow|_GuestListRow)\b'),
      'use AppFlatRow / AppFlatRow.valueLine',
    );
    const allowed = <String>{
      'core/ui/flat_list.dart',
      'core/ui/app_switch.dart',
      'features/feed/presentation/composer_screen.dart',
    };
    final found = <String>[
      for (final file in _libFiles())
        if (!allowed.contains(_rel(file)) &&
            file.readAsStringSync().contains('AppSwitch('))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'a switch row is AppFlatRow.toggle');
  });

  test('media pills are AppMediaPill presets, never their own decoration', () {
    const presets = <String>[
      'duration_chip',
      'sponsored_chip',
      'viewer_count_chip',
      'live_badge',
      'try_on_pill',
    ];
    final found = <String>[
      for (final name in presets)
        if (File(
          'lib/src/core/ui/$name.dart',
        ).readAsStringSync().contains('BoxDecoration'))
          name,
    ];
    expect(found, isEmpty, reason: 'draw the pill with AppMediaPill');
  });

  test('order cards, timelines and pad surfaces are the shared parts', () {
    _expectNoClass(
      RegExp(r'class (_OrderCard|PadCard|_Timeline)\b'),
      'use OrderCard / OrderTimeline / AppSurface(edge: false)',
    );
  });

  test('parts nothing used and the deleted twins stay deleted', () {
    _expectNoClass(
      RegExp(
        'class (AppSectionLabel|AppListGroup|AppListRow|AppListSkeleton|'
        'MediaRow|SnapshotRow|EstimateCard|Countdown|SpringBadge|'
        r'AppLookCard|AppBone|LiveBar|SkeletonLabeledField|SkeletonPillButton)\b',
      ),
      'use the shared part or delete the new copy',
    );
  });

  test('a person with an avatar, a name and a line is a PersonRow', () {
    const own = <String>{
      'features/live_events/presentation/live_viewer_screen.dart',
      'features/messaging/presentation/chat_screen.dart',
      'features/messaging/presentation/group_info_screen.dart',
      'features/models/presentation/model_tag_chips.dart',
      'features/profile/presentation/edit_profile_avatar.dart',
      'features/profile/presentation/unfollow_confirm_sheet.dart',
      'features/stories/presentation/story_player.dart',
    };
    final found = <String>[
      for (final file in _libFiles())
        if (_rel(file).startsWith('features/') &&
            !own.contains(_rel(file)) &&
            RegExp(r'[^A-Za-z]Avatar\(').hasMatch(file.readAsStringSync()))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'draw the row with PersonRow');
  });

  test('accept and decline for an invite is InviteResponse', () {
    final found = <String>[
      for (final file in _libFiles())
        if (!_rel(file).endsWith('invite_response.dart') &&
            file.readAsStringSync().contains(RegExp(r'l10n\.inviteAccept\b')))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'use InviteResponse');
  });

  test(
    'a titled notice is AppBannerRow, never its own icon and text block',
    () {
      _expectNoClass(
        RegExp(r'class (PadNotice|_RequestsBanner)\b'),
        'use AppBannerRow(title:)',
      );
    },
  );

  test('every follow change goes through toggleFollow', () {
    const own = <String>{
      'features/profile/presentation/follow_control.dart',
      'features/profile/presentation/unfollow_confirm_sheet.dart',
      'core/ui/follow_chip.dart',
      'core/ui/person_row.dart',
    };
    final found = <String>[
      for (final file in _libFiles())
        if (!own.contains(_rel(file)) &&
            RegExp(
              r'showUnfollowConfirmSheet\(|[^A-Za-z]FollowChip\(',
            ).hasMatch(file.readAsStringSync()))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'use toggleFollow / FollowControl');
  });

  test('tab rows are AppTabs, audience picks are AppChoiceRow', () {
    for (final name in <String>['profile_tabs', 'feed_tabs']) {
      final s = File('lib/src/core/ui/$name.dart').readAsStringSync();
      expect(s, contains('AppTabs('), reason: '$name is a preset of AppTabs');
      expect(s, isNot(contains('BoxDecoration')), reason: '$name draws no tab');
    }
    expect(
      File('lib/src/core/ui/audience_selector.dart').readAsStringSync(),
      contains('AppChoiceRow('),
    );
    _expectNoClass(
      RegExp(r'class (_AudienceChip|_FeedTab)\b|AppTabsActive'),
      'use AppTabs / AppMediaPill(tone: accent)',
    );
  });

  test('text and select fields are AppTextField / AppSelectField', () {
    _expectNoClass(RegExp(r'class PadSelectField\b'), 'use AppSelectField');
    final found = <String>[
      for (final file in _libFiles())
        if (!_rel(file).startsWith('core/ui/') &&
            _rel(file) !=
                'features/stories/presentation/story_creator_screen.dart' &&
            file.readAsStringSync().contains('InputDecoration('))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'use AppTextField (underline: for iPad)');
  });

  test(
    'round buttons over media are AppIconButton, glass fills stay in core',
    () {
      _expectNoClass(
        RegExp(r'class (_FlipChip|_NextDisc)\b'),
        'use AppIconButton(style: media)',
      );
      final found = <String>[
        for (final file in _libFiles())
          if (_rel(file).startsWith('features/') &&
              RegExp(
                r'colors\.(glassPill|mediaPill)\b',
              ).hasMatch(file.readAsStringSync()))
            _rel(file),
      ];
      expect(
        found,
        isEmpty,
        reason: 'features use AppIconButton / AppMediaPill',
      );
    },
  );

  test('blurred picture backdrops are BlurredBackdrop', () {
    final found = <String>[
      for (final file in _libFiles())
        if (_rel(file) != 'core/ui/blurred_backdrop.dart' &&
            RegExp(
              r'ImageFilter\.blur|CameraWindowBackdrop',
            ).hasMatch(file.readAsStringSync()) &&
            file.readAsStringSync().contains('ImageFiltered('))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'use BlurredBackdrop(scrim:)');
    _expectNoClass(
      RegExp(r'class CameraWindowBackdrop\b'),
      'use BlurredBackdrop',
    );
  });

  test('dashed add tiles are UploadSlot', () {
    final found = <String>[
      for (final file in _libFiles())
        if (_rel(file) != 'core/ui/upload_slot.dart' &&
            RegExp(
              r'class _?Dashed\w*\s+extends\s+CustomPainter|_Dashed\w*\(',
            ).hasMatch(file.readAsStringSync()))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'use UploadSlot / DashedFrame');
    _expectNoClass(RegExp(r'class (_AddZone|_AddTile)\b'), 'use UploadSlot');
  });

  test('number-and-label blocks are AppStat', () {
    final found = <String>[
      for (final file in _libFiles())
        if (!_rel(file).startsWith('core/theme/') &&
            _rel(file) != 'core/ui/stat.dart' &&
            RegExp(
              r'type(ography)?\.(measureFigure|countLarge)\b',
            ).hasMatch(file.readAsStringSync()) &&
            !const <String>{
              'core/ui/receipt_row.dart',
              'core/ui/media_action.dart',
            }.contains(_rel(file)))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'use AppStat (plain, tile or count)');
  });

  test('tinted glyph discs are IconDisc', () {
    final found = <String>[
      for (final file in _libFiles())
        if (_rel(file) != 'core/ui/icon_disc.dart' &&
            RegExp(
              r'color: colors\.(accentTint|bgRaised),\s*'
              r'shape: BoxShape\.circle',
            ).hasMatch(file.readAsStringSync()))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'use IconDisc(size:, tone:)');
  });

  test('session rows and label-and-figure lines are shared parts', () {
    _expectNoClass(
      RegExp(r'class _SessionRow\b(?![\s\S]*AppFlatRow\.trailing)'),
      'a session row is AppFlatRow.trailing',
    );
    for (final name in <String>[
      'features/orders/presentation/shipping_widgets.dart',
      'features/orders/presentation/order_detail_screen.dart',
      'features/orders/presentation/request_stepper_screen.dart',
      'features/orders/presentation/pad/request_pad.dart',
    ]) {
      expect(
        File('lib/src/$name').readAsStringSync(),
        contains('AppValueLine('),
        reason: '$name sets its label-and-figure lines with AppValueLine',
      );
    }
  });

  test('hairline frames are rowHairline', () {
    final found = <String>[
      for (final file in _libFiles())
        if (!const <String>{
              'core/ui/ui_kit.dart',
              'core/ui/side_rail.dart',
            }.contains(_rel(file)) &&
            RegExp(
              r'Border\(\s*(bottom|top):\s*BorderSide\(\s*color:\s*[\w.]*lineHairline',
            ).hasMatch(file.readAsStringSync()))
          _rel(file),
    ];
    expect(found, isEmpty, reason: 'use rowHairline(colors, top:)');
  });

  test('text-shaped skeleton bars are SkeletonText', () {
    _expectNoClass(
      RegExp('SkeletonTextBar|SkeletonParagraph|skeletonLineHeight'),
      'use SkeletonText(style:, width:, lines:)',
    );
    expect(File('lib/src/core/ui/skeleton_parts.dart').existsSync(), isFalse);
  });

  test('a model-viewer is handed its glb by LocalGlb, never a remote URL', () {
    // The web view fetches a remote glb across origins and the storage
    // bucket refuses it (the Measure 3D "could not be shown" on iOS).
    final found = <String>[];
    final viewer = RegExp(r'\bModelViewer\(');
    final local = RegExp(r'\bLocalGlb\(');
    for (final file in _libFiles()) {
      final s = file.readAsStringSync();
      final viewers = viewer.allMatches(s).length;
      if (viewers > 0 && local.allMatches(s).length < viewers) {
        found.add(_rel(file));
      }
    }
    expect(found, isEmpty, reason: 'wrap ModelViewer in LocalGlb(builder:)');
  });

  test('every 3D body is lit by the one shared viewer config', () {
    // Measure and Try On show the same person; their light, exposure,
    // shadow and tone mapping live in core/ui/body_viewer.dart only.
    const shared = 'core/ui/body_viewer.dart';
    final found = <String>[];
    final own = RegExp(
      r'\bModelViewer\(|\bexposure:|\bshadowIntensity:|\bshadowSoftness:|'
      r"tone-mapping|\.hdr'",
    );
    for (final file in _libFiles()) {
      final rel = _rel(file);
      if (rel == shared) continue;
      if (own.hasMatch(file.readAsStringSync())) found.add(rel);
    }
    expect(
      found,
      isEmpty,
      reason: 'draw the body with buildBodyModelViewer (core/ui/body_viewer)',
    );
  });

  test('every 3D view times its load and fails with ViewerFailed', () {
    // Try On sat on "Fitting to your body", the Vault stood blank and the
    // Measure rings stood over a banner: one failed state, one load clock.
    final found = <String>[];
    final spec = RegExp(r'\b(?:BodyViewerSurfaceSpec|TryOnStageSurfaceSpec)\(');
    for (final file in _libFiles()) {
      final s = file.readAsStringSync();
      if (!spec.hasMatch(s)) continue;
      final banner =
          s.contains('AppBanner(') && !s.contains('class ViewerFailed');
      if (!s.contains('with ViewerLoadWatch') || banner) {
        found.add(_rel(file));
      }
    }
    expect(
      found,
      isEmpty,
      reason: 'mix in ViewerLoadWatch and show ViewerFailed, not an AppBanner',
    );
  });
}

void _expectNoClass(RegExp pattern, String reason) {
  final found = <String>[
    for (final file in _libFiles())
      if (pattern.hasMatch(file.readAsStringSync())) _rel(file),
  ];
  expect(found, isEmpty, reason: reason);
}
