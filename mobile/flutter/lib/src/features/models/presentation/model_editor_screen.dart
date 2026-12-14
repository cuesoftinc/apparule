import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_date_sheet.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/model_tile.dart';
import 'package:apparule/src/features/models/presentation/models_providers.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The signed-in model's own editor: headline, bio, height, sizes, city, the
/// bookable switch and the portfolio of walks and shoots.
class ModelEditorScreen extends ConsumerWidget {
  const ModelEditorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final mine = ref.watch(myModelProfileProvider);
    return switch (mine) {
      AsyncValue(:final value?) => ModelEditorForm(initial: value),
      AsyncError() => LivePage(
        title: l10n.modelEditorTitle,
        body: LiveLoadFailed(
          title: l10n.modelLoadFailedTitle,
          onRetry: () => ref.invalidate(myModelProfileProvider),
        ),
      ),
      _ => LivePage(
        title: l10n.modelEditorTitle,
        actions: const <Widget>[
          Skeleton.block(
            width: double.infinity,
            height: AppLayoutTokens.controlHeight,
            round: true,
          ),
        ],
        body: const ModelEditorSkeleton(),
      ),
    };
  }
}

/// The editor's loading layout: the fields, the switch and the portfolio
/// tiles where the loaded form puts them.
class ModelEditorSkeleton extends StatelessWidget {
  const ModelEditorSkeleton({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: appScrollPadding(
      context,
      const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        0,
        AppSpaceTokens.s16,
        AppSpaceTokens.s24,
      ),
    ),
    children: <Widget>[
      const SkeletonField(labelWidth: 96),
      const SizedBox(height: AppSpaceTokens.s12),
      const SkeletonField(labelWidth: 40, lines: 3),
      for (var i = 0; i < 7; i++) ...const <Widget>[
        SizedBox(height: AppSpaceTokens.s12),
        SkeletonField(),
      ],
      const SizedBox(height: AppSpaceTokens.s12),
      const SkeletonField(labelWidth: 64, lines: 3),
      const AppFlatRowSkeleton(),
      const AppSectionHeadSkeleton(),
      const ModelGridSkeleton(count: 4),
    ],
  );
}

class ModelEditorForm extends ConsumerStatefulWidget {
  const ModelEditorForm({required this.initial, super.key});

  final MyModelProfile initial;

  @override
  ConsumerState<ModelEditorForm> createState() => _ModelEditorFormState();
}

class _ModelEditorFormState extends ConsumerState<ModelEditorForm> {
  late final TextEditingController _headline;
  late final TextEditingController _bio;
  late final TextEditingController _height;
  late final TextEditingController _bust;
  late final TextEditingController _waist;
  late final TextEditingController _hip;
  late final TextEditingController _shoe;
  late final TextEditingController _dress;
  late final TextEditingController _city;
  late final TextEditingController _rateNote;
  late bool _bookable;
  late List<PortfolioItem> _portfolio;
  bool _saving = false;
  String? _heightError;

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    String text(Object? value) => value == null ? '' : '$value';
    _headline = TextEditingController(text: p.headline);
    _bio = TextEditingController(text: p.bio);
    _height = TextEditingController(text: text(p.heightCm));
    _bust = TextEditingController(text: text(p.sizes.bustCm));
    _waist = TextEditingController(text: text(p.sizes.waistCm));
    _hip = TextEditingController(text: text(p.sizes.hipCm));
    _shoe = TextEditingController(text: text(p.sizes.shoeEu));
    _dress = TextEditingController(text: p.sizes.dress ?? '');
    _city = TextEditingController(text: p.city ?? '');
    _rateNote = TextEditingController(text: p.rateNote);
    _bookable = p.bookable;
    _portfolio = <PortfolioItem>[...p.portfolio];
  }

  @override
  void dispose() {
    for (final controller in <TextEditingController>[
      _headline,
      _bio,
      _height,
      _bust,
      _waist,
      _hip,
      _shoe,
      _dress,
      _city,
      _rateNote,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _number(TextEditingController controller) =>
      int.tryParse(controller.text.trim());

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final l10n = context.l10n;
    final height = _number(_height);
    if (height != null && (height < 120 || height > 230)) {
      setState(() => _heightError = l10n.modelHeightInvalid);
      return;
    }
    setState(() {
      _heightError = null;
      _saving = true;
    });
    final profile = MyModelProfile(
      headline: _headline.text.trim(),
      bio: _bio.text.trim(),
      heightCm: height,
      sizes: ModelSizes(
        bustCm: _number(_bust),
        waistCm: _number(_waist),
        hipCm: _number(_hip),
        shoeEu: _number(_shoe),
        dress: _dress.text.trim().isEmpty ? null : _dress.text.trim(),
      ),
      city: _city.text.trim().isEmpty ? null : _city.text.trim(),
      bookable: _bookable,
      rateNote: _rateNote.text.trim(),
      portfolio: _portfolio,
    );
    final ok = await runAction(context, () async {
      await ref.read(modelsRepositoryProvider).saveMyProfile(profile);
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      ref.invalidate(myModelProfileProvider);
      showAppToast(context, l10n.modelSavedToast, kind: ToastKind.success);
    }
  }

  Future<void> _remove(PortfolioItem item) async {
    final ok = await runAction(
      context,
      () => ref.read(modelsRepositoryProvider).removePortfolioItem(item.id),
    );
    if (ok && mounted) {
      setState(
        () => _portfolio = <PortfolioItem>[
          for (final other in _portfolio)
            if (other.id != item.id) other,
        ],
      );
    }
  }

  Future<void> _add() async {
    final item = await Sheet.show<PortfolioItem>(
      context,
      title: context.l10n.modelAddPortfolio,
      child: const _PortfolioForm(),
    );
    if (item != null && mounted) {
      setState(() => _portfolio = <PortfolioItem>[..._portfolio, item]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final digits = <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly];
    Widget number(
      String label,
      TextEditingController controller,
      String hint, {
      String? error,
    }) => AppTextField(
      label: label,
      hintText: hint,
      controller: controller,
      errorText: error,
      keyboardType: TextInputType.number,
      inputFormatters: digits,
      enabled: !_saving,
    );
    return LivePage(
      title: l10n.modelEditorTitle,
      actions: <Widget>[
        Button(
          label: l10n.modelSave,
          expand: true,
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
      body: Builder(
        builder: (context) => ListView(
          padding: appScrollPadding(
            context,
            const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              0,
              AppSpaceTokens.s16,
              AppSpaceTokens.s24,
            ),
          ),
          children: <Widget>[
            if (!(ref.watch(signedInViewerProvider).value?.isAdult ?? true))
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
                child: Text(
                  l10n.modelMinorNote,
                  style: context.appType.caption.copyWith(
                    color: context.appColors.textSecondary,
                  ),
                ),
              ),
            AppTextField(
              label: l10n.modelHeadline,
              controller: _headline,
              hintText: l10n.modelHeadlineHint,
              maxLength: 80,
              enabled: !_saving,
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            AppTextField(
              label: l10n.modelBio,
              hintText: l10n.fieldHintBio,
              controller: _bio,
              minLines: 3,
              maxLines: 6,
              maxLength: 500,
              enabled: !_saving,
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            AppTextField(
              label: l10n.modelCity,
              hintText: l10n.padRequestHintCity,
              controller: _city,
              enabled: !_saving,
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            number(
              l10n.modelHeightField,
              _height,
              l10n.fieldHintModelHeight,
              error: _heightError,
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            number(l10n.modelBustField, _bust, l10n.fieldHintModelBust),
            const SizedBox(height: AppSpaceTokens.s12),
            number(l10n.modelWaistField, _waist, l10n.fieldHintModelWaist),
            const SizedBox(height: AppSpaceTokens.s12),
            number(l10n.modelHipField, _hip, l10n.fieldHintModelHip),
            const SizedBox(height: AppSpaceTokens.s12),
            number(l10n.modelShoeField, _shoe, l10n.fieldHintModelShoe),
            const SizedBox(height: AppSpaceTokens.s12),
            AppTextField(
              label: l10n.modelDressField,
              hintText: l10n.fieldHintDressSize,
              controller: _dress,
              enabled: !_saving,
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            AppTextField(
              label: l10n.modelRateNote,
              controller: _rateNote,
              hintText: l10n.modelRateNoteHint,
              maxLines: 3,
              enabled: !_saving,
            ),
            AppFlatRow.toggle(
              icon: AppIcons.calendar,
              title: l10n.modelBookable,
              detail: l10n.modelBookableMeta,
              value: _bookable,
              onChanged: _saving ? null : (v) => setState(() => _bookable = v),
            ),
            AppSectionHead(
              l10n.modelPortfolio,
              actionLabel: l10n.modelPortfolioAdd,
              onAction: () => unawaited(_add()),
            ),
            if (_portfolio.isEmpty)
              Text(
                l10n.modelPortfolioEmpty,
                style: context.appType.body.copyWith(
                  color: context.appColors.textSecondary,
                ),
              )
            else
              ModelTiles(
                shrinkWrap: true,
                tiles: <ModelTileData>[
                  for (final item in _portfolio)
                    ModelTileData(
                      title: item.title,
                      meta: item.kind == PortfolioKind.walk
                          ? l10n.modelPortfolioKindWalk
                          : l10n.modelPortfolioKindShoot,
                      imageUrl: item.mediaUrl,
                      onRemove: () => unawaited(_remove(item)),
                      removeLabel: l10n.modelPortfolioRemoveLabel(item.title),
                    ),
                ],
              ),
            const AppScreenTail(),
          ],
        ),
      ),
    );
  }
}

/// The add-to-portfolio form: walk or shoot, a title, the day and an optional
/// picture. Pops the saved item.
class _PortfolioForm extends ConsumerStatefulWidget {
  const _PortfolioForm();

  @override
  ConsumerState<_PortfolioForm> createState() => _PortfolioFormState();
}

class _PortfolioFormState extends ConsumerState<_PortfolioForm> {
  final TextEditingController _title = TextEditingController();
  PortfolioKind _kind = PortfolioKind.walk;
  DateTime? _on;
  String? _picture;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDay(BuildContext anchor) async {
    final l10n = context.l10n;
    final now = ref.read(clockProvider)();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showAppDateSheet(
      context,
      title: l10n.modelPortfolioPickDate,
      confirmLabel: l10n.bookingConfirmDate,
      previousMonthLabel: l10n.bookingPreviousMonth,
      nextMonthLabel: l10n.bookingNextMonth,
      initial: _on ?? today,
      first: DateTime(today.year - 20),
      last: today,
      anchor: anchor,
    );
    if (picked != null && mounted) setState(() => _on = picked);
  }

  Future<void> _pickPicture() async {
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: 1);
    if (picked.isNotEmpty && mounted) {
      setState(() => _picture = picked.first.url);
    }
  }

  Future<void> _save() async {
    final day = _on;
    if (day == null || _title.text.trim().isEmpty) return;
    setState(() => _saving = true);
    PortfolioItem? saved;
    final ok = await runAction(context, () async {
      saved = await ref
          .read(modelsRepositoryProvider)
          .addPortfolioItem(
            kind: _kind,
            title: _title.text.trim(),
            occurredOn: day,
            mediaUrl: _picture,
          );
    });
    if (!mounted) return;
    if (ok && saved != null) {
      Navigator.of(context).pop(saved);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ready = _on != null && _title.text.trim().isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        AppSegmentedControl<PortfolioKind>(
          segments: <(PortfolioKind, String)>[
            (PortfolioKind.walk, l10n.modelPortfolioKindWalk),
            (PortfolioKind.shoot, l10n.modelPortfolioKindShoot),
          ],
          selected: _kind,
          onChanged: _saving ? null : (kind) => setState(() => _kind = kind),
        ),
        AppTextField(
          label: l10n.modelPortfolioTitleField,
          hintText: l10n.fieldHintPortfolioTitle,
          controller: _title,
          enabled: !_saving,
          onChanged: (_) => setState(() {}),
        ),
        Builder(
          builder: (anchor) => AppSelectField(
            label: l10n.modelPortfolioDateField,
            value: _on == null ? null : formatMonthDayYear(_on!),
            hintText: l10n.modelPortfolioPickDate,
            onPressed: _saving ? null : () => unawaited(_pickDay(anchor)),
          ),
        ),
        Button(
          label: _picture == null
              ? l10n.modelPortfolioPicture
              : l10n.modelPortfolioPictureChange,
          kind: ButtonKind.secondary,
          icon: AppIcons.image,
          onPressed: _saving ? null : () => unawaited(_pickPicture()),
        ),
        if (_picture != null)
          SizedBox(
            height: 96,
            child: AppPhoto(
              image: seedMediaImageOrNull(_picture, width: ImageWidth.card),
              radius: context.appRadii.md,
            ),
          ),
        Button(
          label: l10n.modelPortfolioAdd,
          expand: true,
          loading: _saving,
          onPressed: ready && !_saving ? _save : null,
        ),
      ],
    );
  }
}
