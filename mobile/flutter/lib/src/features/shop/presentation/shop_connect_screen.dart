import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/auth/presentation/auth_hero.dart';
import 'package:apparule/src/features/auth/presentation/auth_step_scaffold.dart';
import 'package:apparule/src/features/onboarding/presentation/onboarding_page.dart';
import 'package:apparule/src/features/shop/data/shop_repository.dart';
import 'package:apparule/src/features/shop/domain/shop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The designer studio's Connect a Cueprise Store: the https address of the
/// store's API connects it, and its ready-made items then show on the
/// designer's profile as a Shop tab.
class ShopConnectScreen extends ConsumerStatefulWidget {
  const ShopConnectScreen({super.key});

  @override
  ConsumerState<ShopConnectScreen> createState() => _ShopConnectScreenState();
}

class _ShopConnectScreenState extends ConsumerState<ShopConnectScreen> {
  final TextEditingController _api = TextEditingController();
  final TextEditingController _front = TextEditingController();
  Shop? _mine;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _api.dispose();
    _front.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final mine = await ref.read(shopRepositoryProvider).mine();
      if (mounted) setState(() => _mine = mine);
    } on Object {
      if (mounted) setState(() => _error = context.l10n.miscShopReadFailed);
    }
  }

  Future<void> _run(Future<Shop?> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = await action();
      ref.invalidate(shopProvider);
      if (mounted) setState(() => _mine = next ?? const Shop());
    } on ShopConnectException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object {
      if (mounted) {
        setState(() => _error = context.l10n.miscSomethingWrongTryAgain);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final repo = ref.read(shopRepositoryProvider);
    final mine = _mine;
    final connected = mine?.connected ?? false;
    return AuthStepScaffold(
      // A designer at work, the Designers page's own photo: the store is
      // theirs, so the sign-in's Welcome picture does not belong here.
      media: AuthHeroPhoto(
        asset: OnboardingPage.designers.imageAsset,
        alignment: OnboardingPage.designers.imageAlignment,
      ),
      header: AppHeader(
        title: context.l10n.copy060,
        backLabel: context.l10n.screenBackLabel,
        onBack: () => context.pop(),
      ),
      lead: AppPageLead(
        eyebrow: connected
            ? mine!.storeName
            : context.l10n.miscShopConnectEyebrow,
        subtitle: connected
            ? context.l10n.miscShopConnectedLead
            : context.l10n.miscShopConnectLead,
      ),
      body: connected
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AppTextField(
                  label: context.l10n.copy061,
                  controller: _api,
                  hintText: 'https://api.yourstore.com',
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: AppSpaceTokens.s12),
                AppTextField(
                  label: context.l10n.copy062,
                  controller: _front,
                  hintText: 'https://yourstore.com',
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.done,
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpaceTokens.s8),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        _error!,
                        style: type.caption.copyWith(color: colors.stateDanger),
                      ),
                    ),
                  ),
              ],
            ),
      actions: connected
          ? Button(
              label: context.l10n.copy063,
              expand: true,
              loading: _busy,
              onPressed: () => _run(() async {
                await repo.disconnect();
                return null;
              }),
            )
          : Button(
              label: context.l10n.copy064,
              expand: true,
              loading: _busy,
              onPressed: () => _run(
                () => repo.connect(
                  apiUrl: _api.text.trim(),
                  storefrontUrl: _front.text.trim(),
                ),
              ),
            ),
    );
  }
}
