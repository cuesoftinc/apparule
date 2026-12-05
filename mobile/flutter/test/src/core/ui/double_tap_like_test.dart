import 'package:apparule/src/core/ui/double_tap_like.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/reduced_motion.dart';

const _media = Key('media');
const _tap = Offset(120, 180);

class _Host extends StatefulWidget {
  const _Host({
    required this.onLike,
    this.kind = FeedPostKind.organic,
    this.onMediaTap,
    this.setLiked = false,
  });

  final VoidCallback onLike;
  final FeedPostKind kind;
  final VoidCallback? onMediaTap;

  /// Mirrors the screens: the like lands in the post a moment later.
  final bool setLiked;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool _liked = false;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 393,
    child: SingleChildScrollView(
      child: FeedPost(
        kind: widget.kind,
        authorName: 'Atelier Zainab',
        authorSubtitle: 'Abuja · Made to Measure',
        media: GestureDetector(
          key: _media,
          onTap: widget.onMediaTap,
          child: const ColoredBox(color: Color(0xFF8E9AB5)),
        ),
        caption: 'Cut to your measure',
        age: '19 hours ago',
        liked: _liked,
        likeCount: '4.7k',
        onLike: () {
          widget.onLike();
          if (widget.setLiked) setState(() => _liked = true);
        },
      ),
    ),
  );
}

Future<void> _doubleTap(WidgetTester tester, [Offset at = _tap]) async {
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 50));
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _finishBurst(WidgetTester tester) async {
  // The ticker starts on the frame after the burst is built.
  await tester.pump();
  await tester.pump(HeartBurst.duration + const Duration(milliseconds: 1));
  await tester.pump();
}

final Finder _burst = find.byType(HeartBurst);

void main() {
  final haptics = <String?>[];

  setUp(() {
    haptics.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String?);
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('a double tap sets the like and bursts at the tap point '
          '(${platform.name} ${brightness.name})', (tester) async {
        var likes = 0;
        await pumpComponent(
          tester,
          _Host(onLike: () => likes++, setLiked: true),
          brightness: brightness,
          platform: platform,
          size: const Size(430, 1200),
          alignment: Alignment.topCenter,
        );
        await _doubleTap(tester);
        expect(likes, 1);
        expect(_burst, findsOneWidget);
        expect(haptics, <String?>['HapticFeedbackType.lightImpact']);
        final media = tester.getTopLeft(find.byKey(_media));
        final heart = tester.getCenter(_burst);
        expect(heart.dx, closeTo(_tap.dx, 1));
        expect(heart.dy, closeTo(_tap.dy, 1));
        expect(tester.getSize(_burst), const Size(96, 96));
        expect(media.dy, lessThan(_tap.dy));
        await _finishBurst(tester);
        expect(_burst, findsNothing);
        expect(find.bySemanticsLabel('Unlike'), findsOneWidget);
      });
    }
  }

  testWidgets('a second double tap keeps the like and replays the burst', (
    tester,
  ) async {
    var likes = 0;
    await pumpComponent(
      tester,
      _Host(onLike: () => likes++, setLiked: true),
      alignment: Alignment.topCenter,
      size: const Size(430, 1200),
    );
    await _doubleTap(tester);
    await _finishBurst(tester);
    expect(_burst, findsNothing);
    await _doubleTap(tester, const Offset(300, 250));
    expect(likes, 1);
    expect(_burst, findsOneWidget);
    expect(haptics, hasLength(2));
    await _finishBurst(tester);
    expect(_burst, findsNothing);
  });

  testWidgets('a quick second double tap before the like lands never '
      'toggles it back', (tester) async {
    var likes = 0;
    await pumpComponent(
      tester,
      _Host(onLike: () => likes++),
      alignment: Alignment.topCenter,
      size: const Size(430, 1200),
    );
    await _doubleTap(tester);
    await _doubleTap(tester);
    expect(likes, 1);
    expect(_burst, findsNWidgets(2));
    await _finishBurst(tester);
  });

  testWidgets('a single tap does not like and keeps the media tap', (
    tester,
  ) async {
    var likes = 0;
    var taps = 0;
    await pumpComponent(
      tester,
      _Host(onLike: () => likes++, onMediaTap: () => taps++),
      alignment: Alignment.topCenter,
      size: const Size(430, 1200),
    );
    await tester.tapAt(_tap);
    await tester.pump(const Duration(milliseconds: 400));
    expect(likes, 0);
    expect(taps, 1);
    expect(_burst, findsNothing);
    expect(haptics, isEmpty);
  });

  testWidgets('Reduce Motion fills the like with no burst', (tester) async {
    disableTestAnimations(tester);
    var likes = 0;
    await pumpComponent(
      tester,
      _Host(onLike: () => likes++, setLiked: true),
      alignment: Alignment.topCenter,
      size: const Size(430, 1200),
    );
    await _doubleTap(tester);
    expect(likes, 1);
    expect(_burst, findsNothing);
    expect(find.bySemanticsLabel('Unlike'), findsOneWidget);
    expect(haptics, hasLength(1));
  });

  testWidgets('sponsored media has no double tap like', (tester) async {
    var likes = 0;
    await pumpComponent(
      tester,
      _Host(onLike: () => likes++, kind: FeedPostKind.sponsored),
      alignment: Alignment.topCenter,
      size: const Size(430, 1200),
    );
    await _doubleTap(tester);
    expect(likes, 0);
    expect(_burst, findsNothing);
  });

  testWidgets('the like button pops as it fills, and not under Reduce Motion', (
    tester,
  ) async {
    Widget action({required bool active}) => MediaAction(
      kind: MediaActionKind.like,
      active: active,
      count: '4.7k',
      onPressed: () {},
      semanticLabel: 'Like',
    );
    double scale() => tester
        .widget<ScaleTransition>(
          find.descendant(
            of: find.byType(MediaAction),
            matching: find.byType(ScaleTransition),
          ),
        )
        .scale
        .value;

    await pumpComponent(tester, action(active: false));
    expect(scale(), 1);
    await pumpComponent(tester, action(active: true));
    await tester.pump(const Duration(milliseconds: 60));
    expect(scale(), lessThan(1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(scale(), 1);
  });

  testWidgets('the like button does not pop under Reduce Motion', (
    tester,
  ) async {
    disableTestAnimations(tester);
    Widget action({required bool active}) => MediaAction(
      kind: MediaActionKind.like,
      active: active,
      onPressed: () {},
      semanticLabel: 'Like',
    );
    await pumpComponent(tester, action(active: false));
    await pumpComponent(tester, action(active: true));
    await tester.pump(const Duration(milliseconds: 60));
    final pop = tester.widget<ScaleTransition>(
      find.descendant(
        of: find.byType(MediaAction),
        matching: find.byType(ScaleTransition),
      ),
    );
    expect(pop.scale.value, 1);
  });
}
