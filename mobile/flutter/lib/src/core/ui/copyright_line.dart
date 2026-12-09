import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// The legal line (C39), verbatim: © Cuesoft Inc. 2026. Apparule™ is a
/// Product of Cuesoft Inc. All Rights Reserved. Each Cuesoft Inc. links to
/// cuesoft.io.
class CopyrightLine extends StatefulWidget {
  const CopyrightLine({super.key});

  @override
  State<CopyrightLine> createState() => _CopyrightLineState();
}

class _CopyrightLineState extends State<CopyrightLine> {
  static final Uri _site = Uri.parse('https://cuesoft.io');

  late final TapGestureRecognizer _first = TapGestureRecognizer()
    ..onTap = _open;
  late final TapGestureRecognizer _second = TapGestureRecognizer()
    ..onTap = _open;

  Future<void> _open() =>
      launchUrl(_site, mode: LaunchMode.externalApplication);

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Text.rich(
      TextSpan(
        style: context.appType.caption.copyWith(color: colors.textSecondary),
        children: <InlineSpan>[
          const TextSpan(text: '© '),
          TextSpan(text: 'Cuesoft Inc.', recognizer: _first),
          const TextSpan(text: ' 2026. Apparule™ is a Product of '),
          TextSpan(text: 'Cuesoft Inc.', recognizer: _second),
          const TextSpan(text: ' All Rights Reserved.'),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}
