import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// What a sheet's text fields held when the person reached them, so closing
/// the sheet can tell whether they typed something that would be lost.
///
/// Every text field under the sheet counts (an `EditableText` anywhere in its
/// tree), except a [SearchField] (a filter, not a draft) and anything under
/// [SheetDraftExempt]. A field's baseline is its text the first time the
/// sheet looks at it: just after the sheet opens and on every touch, so
/// before any typing. Text the code sets while the field is not focused and
/// still untouched (a form filled after a load, a reply's `@name`) moves the
/// baseline with it, so only typing counts. A field is a draft once its
/// trimmed text differs from that baseline; typing and then clearing it is
/// no draft.
class SheetDrafts {
  final Map<TextEditingController, String> _baseline =
      <TextEditingController, String>{};
  final List<(TextEditingController, VoidCallback)> _listeners =
      <(TextEditingController, VoidCallback)>[];

  /// Records the baseline of every field under [root] not yet seen.
  void snapshot(BuildContext? root) => _visitFields(root, _track);

  void _track(EditableText field) {
    final controller = field.controller;
    if (_baseline.containsKey(controller)) return;
    var last = _baseline[controller] = _text(controller);
    void follow() {
      final now = _text(controller);
      if (!field.focusNode.hasFocus && _baseline[controller] == last) {
        _baseline[controller] = now;
      }
      last = now;
    }

    controller.addListener(follow);
    _listeners.add((controller, follow));
  }

  /// Stops following the fields (the sheet closed).
  void dispose() {
    for (final (controller, follow) in _listeners) {
      controller.removeListener(follow);
    }
    _listeners.clear();
  }

  /// Whether any field under [root] now differs from its baseline.
  bool changed(BuildContext? root) {
    var changed = false;
    _visit(root, (field) {
      final base = _baseline[field];
      if (base != null && base != _text(field)) changed = true;
    });
    return changed;
  }

  static String _text(TextEditingController field) => field.text.trim();

  static void _visit(
    BuildContext? root,
    void Function(TextEditingController field) found,
  ) => _visitFields(root, (field) => found(field.controller));

  static void _visitFields(
    BuildContext? root,
    void Function(EditableText field) found,
  ) {
    if (root == null || !root.mounted) return;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is SearchField || widget is SheetDraftExempt) return;
      if (widget is EditableText) found(widget);
      element.visitChildren(visit);
    }

    (root as Element).visitChildren(visit);
  }

  static bool _asking = false;

  /// Asks whether to drop what was typed: true on Discard, false on Keep
  /// Editing or a tap outside, null when the question is already on screen
  /// (the sheet and its body may both ask; only one prompt shows).
  static Future<bool?> confirmDiscard(BuildContext context) async {
    if (_asking) return null;
    _asking = true;
    // A focused field under the prompt would take the first tap on a button
    // to drop its focus (and the keyboard, moving the sheet under the
    // finger); drop it first, and give it back on Keep Editing.
    final focus = FocusManager.instance.primaryFocus;
    final hadText = focus?.context?.widget is EditableText;
    if (hadText) focus!.unfocus();
    var keep = true;
    try {
      final l10n = context.l10n;
      final sure = await showConfirmSheet(
        context,
        title: l10n.sheetDiscardTitle,
        body: l10n.eventCreateDiscardBody,
        confirmLabel: l10n.summaryDiscard,
        cancelLabel: l10n.sheetKeepEditing,
      );
      keep = !sure;
      return sure;
    } finally {
      _asking = false;
      if (hadText && keep && focus!.context?.mounted == true) {
        focus.requestFocus();
      }
    }
  }
}

/// Text fields under this are never a draft the sheet guards (a field the
/// sheet itself saves as it goes).
class SheetDraftExempt extends StatelessWidget {
  const SheetDraftExempt({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// The draft guard every modal sheet route carries (C-sheets ruling: a tap
/// outside, Back, the close button and a swipe down all close a sheet, but
/// never silently drop what was typed).
///
/// A pop through `maybePop` (the scrim, Back, the close button) is held while
/// a field holds a draft and the question asked instead; Discard closes the
/// sheet, Keep Editing leaves it as it was. A direct `pop` with a result (a
/// form's own Save or Send) always closes.
mixin SheetDraftGuard<T> on ModalRoute<T> {
  /// The fields of this sheet.
  final SheetDrafts drafts = SheetDrafts();
  bool _discarding = false;

  /// Whether closing now would drop typed text.
  bool get hasDraft => !_discarding && drafts.changed(subtreeContext);

  /// Wraps the sheet's body so every touch records the fields' baselines
  /// before anything is typed into them.
  Widget watchDrafts(Widget child) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => drafts.snapshot(subtreeContext),
    child: child,
  );

  @override
  TickerFuture didPush() {
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => drafts.snapshot(subtreeContext),
    );
    return super.didPush();
  }

  @override
  void dispose() {
    drafts.dispose();
    super.dispose();
  }

  @override
  RoutePopDisposition get popDisposition =>
      hasDraft ? RoutePopDisposition.doNotPop : super.popDisposition;

  @override
  void onPopInvokedWithResult(bool didPop, T? result) {
    super.onPopInvokedWithResult(didPop, result);
    if (!didPop && hasDraft) askToDiscard();
  }

  /// Asks, after the navigator settles, whether to drop the draft; Discard
  /// closes the sheet.
  void askToDiscard() => scheduleMicrotask(() async {
    final context = subtreeContext;
    if (context == null || !context.mounted || !isActive) return;
    final sure = await SheetDrafts.confirmDiscard(context);
    if (sure != true || !isActive) return;
    _discarding = true;
    final navigator = this.navigator!;
    if (isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(this);
    }
  });
}

/// The compact window's modal sheet: the Material bottom sheet route with
/// the draft guard. A swipe down pops it directly (the bottom sheet's own
/// drag), so a swipe that would drop a draft is held here: the sheet rises
/// back and the question is asked.
class SheetRoute<T> extends ModalBottomSheetRoute<T> with SheetDraftGuard<T> {
  SheetRoute({
    required super.builder,
    required super.capturedThemes,
    required super.barrierLabel,
    required super.barrierOnTapHint,
    required super.modalBarrierColor,
  }) : super(
         isScrollControlled: true,
         backgroundColor: Colors.transparent,
         isDismissible: true,
         enableDrag: true,
       );

  @override
  bool didPop(T? result) {
    final sheet = controller;
    // A swipe flings the sheet down before it pops; Save and Close pop a
    // sheet at rest.
    final swiped = sheet != null && sheet.status != AnimationStatus.completed;
    if (result == null && swiped && hasDraft) {
      unawaited(sheet.forward());
      askToDiscard();
      return false;
    }
    return super.didPop(result);
  }
}

/// The medium and expanded window's modal card (and the iPad picker
/// popover): a dialog route over a scrim a tap on which closes it, with the
/// draft guard.
class SheetCardRoute<T> extends RawDialogRoute<T> with SheetDraftGuard<T> {
  SheetCardRoute({
    required super.pageBuilder,
    required super.barrierLabel,
    required super.barrierColor,
    super.transitionDuration,
    super.transitionBuilder,
  }) : super(barrierDismissible: true);
}
