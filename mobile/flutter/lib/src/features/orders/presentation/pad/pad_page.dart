import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The side inset every iPad order page keeps inside its column or pane.
const double kPadInset = AppLayoutTokens.pageMargin;

/// The widest an iPad order or request button gets: a phone's full-width
/// button, never stretched across a pane (C84).
const double kPadButtonMax = 400;

/// An iPad order page: the Ground, the inline header (back, centred title)
/// and a body that fills the rest. Footers sit under the body.
class PadPage extends StatelessWidget {
  const PadPage({
    required this.title,
    required this.body,
    this.onBack,
    this.footer,
    super.key,
  });

  final String title;
  final Widget body;
  final VoidCallback? onBack;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.bgGround,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppHeader(
              title: title,
              onBack: onBack,
              backLabel: onBack == null ? null : context.l10n.screenBackLabel,
            ),
            Expanded(child: body),
            ?footer,
          ],
        ),
      ),
    );
  }
}

/// The scrolling content of a [PadPage]: [kPadInset] sides and room under
/// the last child.
class PadScroll extends StatelessWidget {
  const PadScroll({
    required this.children,
    this.top = AppSpaceTokens.s8,
    this.controller,
    super.key,
  });

  final List<Widget> children;
  final double top;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: controller,
      padding: EdgeInsets.fromLTRB(
        kPadInset,
        top,
        kPadInset,
        AppSpaceTokens.s32,
      ),
      children: children,
    );
  }
}

/// Actions pinned under a pane: [kPadInset] sides and the home-indicator
/// room below.
class PadFooter extends StatelessWidget {
  const PadFooter({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        kPadInset,
        AppSpaceTokens.s8,
        kPadInset,
        AppSpaceTokens.s32,
      ),
      child: child,
    );
  }
}
