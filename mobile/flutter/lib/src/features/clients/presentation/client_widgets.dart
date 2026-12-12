import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:material_ui/material_ui.dart';

const double _rowHeight = 72;

/// The short line of when a client was last measured.
String clientMeasuredLine(
  BuildContext context,
  Client client, [
  DateTime? now,
]) {
  final at = client.measuredAt;
  if (at == null) return context.l10n.clientNotMeasured;
  final days = (now ?? DateTime.now()).difference(at).inDays;
  return context.l10n.clientMeasuredAgo(days < 0 ? 0 : days);
}

/// One client of the book (R21): avatar, name, contact, when they were last
/// measured and the orders; a Shared chip when their own Apparule
/// measurements are linked. [ClientRowSkeleton] draws the same row (R35).
class ClientRow extends StatelessWidget {
  const ClientRow({required this.client, required this.onPressed, super.key});

  final Client client;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final badge = switch (client.share?.status) {
      ShareStatus.active => l10n.clientSharedBadge,
      ShareStatus.pending => l10n.clientAskedBadge,
      _ => null,
    };
    return AppPressable(
      onPressed: onPressed,
      builder: (context, state) => Container(
        constraints: const BoxConstraints(minHeight: _rowHeight),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s16,
          vertical: AppSpaceTokens.s12,
        ),
        decoration: BoxDecoration(
          color: state.pressed
              ? colors.overlayPressed
              : state.hovered
              ? colors.overlayHover
              : Colors.transparent,
          border: Border(bottom: BorderSide(color: colors.lineHairline)),
        ),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Avatar(name: client.name),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    client.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodyStrong.copyWith(color: colors.textPrimary),
                  ),
                  Text(
                    client.contact.trim().isEmpty
                        ? l10n.clientNoContact
                        : client.contact,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Text(
                  clientMeasuredLine(context, client),
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    if (badge != null)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.accentTint,
                          borderRadius: BorderRadius.circular(
                            AppRadiusTokens.full,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpaceTokens.s8,
                            vertical: AppSpaceTokens.s2,
                          ),
                          child: Text(
                            badge,
                            style: type.caption.copyWith(
                              color: colors.accentPressed,
                            ),
                          ),
                        ),
                      ),
                    Text(
                      l10n.clientOrdersCount(client.orderCount),
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ],
            ),
            Icon(
              AppIcons.chevronRight,
              size: AppIconTokens.sm,
              color: colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// The loading row: the loaded row's avatar, two lines and the right-hand
/// pair, so nothing moves when the clients arrive (R35).
class ClientRowSkeleton extends StatelessWidget {
  const ClientRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      constraints: const BoxConstraints(minHeight: _rowHeight),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s12,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.lineHairline)),
      ),
      child: const Row(
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Skeleton.block(width: 44, height: 44, round: true),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Skeleton.block(width: 140, height: 16),
                Skeleton.block(width: 100, height: 12),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Skeleton.block(width: 96, height: 12),
              Skeleton.block(width: 56, height: 12),
            ],
          ),
          Skeleton.block(width: 20, height: 20, round: true),
        ],
      ),
    );
  }
}
