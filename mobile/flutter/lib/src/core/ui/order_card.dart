import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The ten lifecycle states the Figma `Order Card` Status axis draws
/// (531:4219); callers map their order status onto one of these.
enum OrderCardStatus {
  requested,
  quoted,
  paid,
  inProgress,
  shipped,
  delivered,
  refunded,
  declined,
  disputed,
  cancelled,
}

/// OrderCard — the Figma `Order Card` set (531:4219): the look, the title,
/// "Designer · handle", the price (through `formatMoney`, passed in) and
/// the status badge. One card for the Orders list and the Order Detail
/// summary. Danger tone is only on Disputed (D91); Declined and Cancelled
/// use the neutral badge.
class OrderCard extends StatelessWidget {
  const OrderCard({
    required this.title,
    required this.subtitle,
    required this.price,
    required this.statusLabel,
    required this.status,
    required this.image,
    this.onPressed,
    super.key,
  });

  final String title;
  final String subtitle;
  final String price;
  final String statusLabel;
  final OrderCardStatus status;
  final ImageProvider<Object>? image;
  final VoidCallback? onPressed;

  AppBadgeKind get _badge => switch (status) {
    OrderCardStatus.delivered => AppBadgeKind.fitsYou,
    OrderCardStatus.quoted || OrderCardStatus.disputed => AppBadgeKind.tight,
    _ => AppBadgeKind.neutral,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final body = Row(
      children: <Widget>[
        AppPhoto(
          image: image,
          width: 72,
          height: 72,
          radius: context.appRadii.sm,
        ),
        const SizedBox(width: AppSpaceTokens.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.bodyStrong.copyWith(color: colors.textPrimary),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
              const SizedBox(height: AppSpaceTokens.s4),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      price,
                      maxLines: 1,
                      style: type.price.copyWith(
                        color: colors.textPrimary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                  AppBadge(label: statusLabel, kind: _badge),
                ],
              ),
            ],
          ),
        ),
      ],
    );
    final padded = Padding(
      padding: const EdgeInsets.all(AppSpaceTokens.s12),
      child: body,
    );
    if (onPressed == null) return padded;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: '$title, $statusLabel, $price',
      builder: (context, state) => padded,
    );
  }
}
