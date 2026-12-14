import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The repositories whose reads can carry another person's content.
const String _contentRepositories =
    'post|reel|story|feed|conversation|live|event|notification|profile|ads';

/// Providers that read a content repository but only ever hold the viewer's
/// own things or an editorial calendar, so a block changes nothing in them.
const Map<String, String> _ownOnly = <String, String>{
  'adsOwnPostsProvider': "the viewer's own looks to promote",
  'adsTotalsProvider': "the viewer's own campaign totals",
  'adsCampaignProvider': "one of the viewer's own campaigns",
  'adsReportProvider': "the viewer's own campaign report",
  'adsRateCardProvider': 'the price list',
  'iapOffersProvider': 'the App Store price list',
  'iapDeliveryProvider': "the viewer's own store purchases",
  'adsCreditProvider': "the viewer's own promotion credit",
  '_weeksProvider': 'the fashion week calendar',
  'bodyRepositoryProvider': "the viewer's own body",
  'bodyChoiceProvider': "the viewer's own body choice",
  'measurePortraitViewModelProvider':
      "the viewer's own portrait; it only writes the viewer's body choice",
  'summaryProvider': "the viewer's own live summary",
  'ownLooksProvider': "the viewer's own looks a live can pin",
  '_storyStillProvider': "the viewer's own story a reply answers",
  '_ownPostsProvider': "the viewer's own looks a sketch can attach",
  'reelLookOptionsProvider': "the viewer's own looks a Reel can tag",
  'hostedEventsProvider': 'the events the viewer hosts',
  'ticketTiersProvider': "one event's ticket prices",
  'parentConsentNoticeListProvider': "the viewer's own parent approval notices",
};

final RegExp _boundary = RegExp(
  '^(final |late final |class |abstract class |typedef |enum |extension '
  r'|mixin |///|@|[A-Za-z_][\w<>?, ]*\s+[a-z_]\w*\s*\()',
  multiLine: true,
);
final RegExp _declaration = RegExp(
  r'^(?:final|late final)\s+[^=;]*?\b(\w+Provider)\s*=',
);
final RegExp _class = RegExp(r'^(?:abstract\s+)?class\s+(\w+)\b');
final RegExp _readsContent = RegExp(
  r'ref\s*\.\s*(?:watch|read)\(\s*(?:'
  '$_contentRepositories'
  r')RepositoryProvider\s*\)',
);
final RegExp _watches = RegExp(r'ref\s*\.\s*watch\(\s*(\w+Provider)');

typedef _Provider = ({String file, Set<String> watches, bool content});

/// Every top-level provider under lib/src with what it watches and whether it
/// reads a content repository (itself or in its Notifier class).
Map<String, _Provider> _providers() {
  final out = <String, _Provider>{};
  final files = Directory('lib/src')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));
  for (final file in files) {
    final source = file.readAsStringSync();
    final starts = <int>[
      for (final m in _boundary.allMatches(source)) m.start,
      source.length,
    ];
    final chunks = <String>[
      for (var i = 0; i < starts.length - 1; i++)
        source.substring(starts[i], starts[i + 1]),
    ];
    final classes = <String, String>{
      for (final c in chunks)
        if (_class.firstMatch(c) case final m?) m.group(1)!: c,
    };
    for (final chunk in chunks) {
      final m = _declaration.firstMatch(chunk);
      if (m == null) continue;
      final body = StringBuffer(chunk);
      for (final n in RegExp(r'\(\s*(\w+)\.new\s*\)').allMatches(chunk)) {
        body.write(classes[n.group(1)] ?? '');
      }
      out[m.group(1)!] = (
        file: file.path,
        watches: <String>{
          for (final w in _watches.allMatches(body.toString())) w[1]!,
        },
        content: _readsContent.hasMatch(body.toString()),
      );
    }
  }
  return out;
}

/// Apple guideline 1.2: a block leaves every screen at once. A screen that
/// lists other people's content does so through a provider; each such
/// provider is re-read by the post-block step, derives from one that is, or
/// is named above as holding only the viewer's own things.
void main() {
  test('every provider that reads other people content is in the post-block '
      'step', () {
    final fanOut = <String>{
      for (final m in RegExp(r'invalidate\((\w+)\)').allMatches(
        File(
          'lib/src/features/safety/presentation/block_actions.dart',
        ).readAsStringSync(),
      ))
        m.group(1)!,
    };
    final providers = _providers();
    bool refreshed(String name, [Set<String> seen = const <String>{}]) {
      if (fanOut.contains(name)) return true;
      final p = providers[name];
      if (p == null || seen.contains(name)) return false;
      return p.watches.any((w) => refreshed(w, <String>{...seen, name}));
    }

    final content = <String>[
      for (final e in providers.entries)
        if (e.value.content) e.key,
    ];
    // The scan read the code: it found the content providers it must.
    expect(content.length, greaterThan(20));
    expect(fanOut.length, greaterThan(20));

    final missing = <String>[
      for (final name in content)
        if (!refreshed(name) && !_ownOnly.containsKey(name))
          '$name (${providers[name]!.file})',
    ];
    expect(
      missing,
      isEmpty,
      reason:
          'these providers read other people content and a block leaves '
          'them stale: add them to BlockActions._fanOut',
    );
    final stale = <String>[
      for (final name in _ownOnly.keys)
        if (!content.contains(name) || refreshed(name)) name,
    ];
    expect(stale, isEmpty, reason: 'these exemptions no longer apply');
  });
}
