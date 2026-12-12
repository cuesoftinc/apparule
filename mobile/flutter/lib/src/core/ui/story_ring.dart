import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Story Ring` Kind axis (276:910), plus [none]: a person with no
/// story, the bare photo filling its circle with no ring.
enum StoryRingKind { unseen, seen, live, ownAdd, none }

/// The Figma `Story Ring` Size axis: L 72, S 44, XL 86 for a profile header
/// (Instagram's avatar) and Post 40 for a feed post's header (a 32 photo in
/// its ring).
enum StoryRingSize {
  xl(86, 74),
  l(72, 60),
  s(44, 24),
  post(40, 32);

  const StoryRingSize(this.box, this.photo);

  final double box;
  final double photo;
}

/// StoryRing — the Figma `Story Ring` set (276:910). Unseen and Live draw a
/// solid violet ring around the photo, Seen a 1 px grey ring, Own Add the
/// bare photo with a plus badge; Live carries the red pill straddling the
/// bottom. [loading] draws the ring dashed (MI-8). `onPressed == null` is
/// Disabled. An Own Add ring without its [addBadge] is the own photo where
/// no story can be made; with nothing to open it is a picture, not a button.
class StoryRing extends StatelessWidget {
  const StoryRing({
    required this.name,
    required this.image,
    this.kind = StoryRingKind.unseen,
    this.size = StoryRingSize.l,
    this.loading = false,
    this.onPressed,
    this.semanticLabel,
    this.addBadge = true,
    super.key,
  });

  /// Own Add: the plus badge, drawn only where a story can be made.
  final bool addBadge;

  final String name;
  final ImageProvider<Object>? image;
  final StoryRingKind kind;
  final StoryRingSize size;
  final bool loading;
  final VoidCallback? onPressed;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final box = size.box;
    final large = size != StoryRingSize.s;
    final ring = switch (kind) {
      StoryRingKind.unseen || StoryRingKind.live => colors.accentDefault,
      StoryRingKind.seen => colors.lineHairline,
      StoryRingKind.ownAdd || StoryRingKind.none => null,
    };
    final ringWidth = kind == StoryRingKind.seen ? 1.0 : 2.0;
    final ringBox = large ? box : 32.0;
    final bare =
        kind == StoryRingKind.ownAdd ||
        (kind == StoryRingKind.none && large && size != StoryRingSize.post);
    final photo = bare ? ringBox : size.photo;
    final body = SizedBox.square(
      dimension: box,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: <Widget>[
          if (ring != null)
            SizedBox.square(
              dimension: ringBox,
              child: CustomPaint(
                painter: _RingPainter(
                  color: ring,
                  width: ringWidth,
                  dashed: loading,
                ),
              ),
            ),
          Container(
            width: photo,
            height: photo,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.bgRaised,
            ),
            foregroundDecoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: colors.lineHairline),
            ),
            child: Stack(
              fit: StackFit.expand,
              alignment: Alignment.center,
              children: <Widget>[
                Center(
                  child: ExcludeSemantics(
                    child: Avatar(
                      name: name,
                      size: switch (size) {
                        StoryRingSize.post => AvatarSize.s32,
                        StoryRingSize.s => AvatarSize.xs,
                        _ => AvatarSize.s56,
                      },
                    ),
                  ),
                ),
                if (image != null) AvatarPhoto(image: image!),
              ],
            ),
          ),
          if (kind == StoryRingKind.ownAdd && addBadge)
            PositionedDirectional(
              end: 0,
              bottom: 0,
              child: Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.textPrimary,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.bgSurface, width: 2),
                ),
                child: CustomPaint(
                  size: const Size.square(12),
                  painter: _PlusPainter(color: colors.bgSurface),
                ),
              ),
            ),
          if (kind == StoryRingKind.live && large && size != StoryRingSize.post)
            const Positioned(bottom: 0, child: LiveBadge()),
        ],
      ),
    );
    if (onPressed == null &&
        (kind == StoryRingKind.none ||
            (kind == StoryRingKind.ownAdd && !addBadge))) {
      return Semantics(
        image: true,
        label: semanticLabel ?? name,
        child: ExcludeSemantics(
          child: size == StoryRingSize.post
              ? SizedBox.square(dimension: 44, child: Center(child: body))
              : body,
        ),
      );
    }
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: semanticLabel ?? name,
      // A post header's 40 px ring still has a 44 px target.
      builder: (context, state) => size == StoryRingSize.post
          ? SizedBox.square(dimension: 44, child: Center(child: body))
          : body,
    );
  }
}

/// The 12 px Add Plus: a 7 px cross on a 1.75 px round stroke.
class _PlusPainter extends CustomPainter {
  const _PlusPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.75;
    canvas
      ..drawLine(const Offset(6, 2.5), const Offset(6, 9.5), paint)
      ..drawLine(const Offset(2.5, 6), const Offset(9.5, 6), paint);
  }

  @override
  bool shouldRepaint(_PlusPainter old) => old.color != color;
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.color,
    required this.width,
    required this.dashed,
  });

  final Color color;
  final double width;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final rect = (Offset.zero & size).deflate(width / 2 + 1);
    if (!dashed) {
      canvas.drawOval(rect, paint);
      return;
    }
    const dashes = 24;
    const sweep = 3.14159265 * 2 / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.6, false, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.width != width || old.dashed != dashed;
}
