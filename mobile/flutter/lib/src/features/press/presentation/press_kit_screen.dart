import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// A designer's or an event's press kit: the biography, the approved images
/// and the contacts. Its owner edits it and decides whether it shows; a
/// reader sees contacts only when verified press.
class PressKitScreen extends ConsumerWidget {
  const PressKitScreen.designer({required String username, super.key})
    : _key = 'designer:$username',
      eventId = null;

  const PressKitScreen.event({required String id, super.key})
    : _key = 'event:$id',
      eventId = id;

  final String _key;
  final String? eventId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final kit = ref.watch(pressKitProvider(_key));
    return LivePage(
      title: l10n.pressKitTitle,
      body: switch (kit) {
        AsyncValue(:final value?) when value.canEdit => _KitEditor(
          kit: value,
          eventId: eventId,
          keyName: _key,
        ),
        AsyncValue(:final value?) => _KitReader(kit: value),
        AsyncError() => LiveStateView.empty(
          icon: AppIcons.image,
          title: l10n.pressKitEmpty,
        ),
        _ => const _KitSkeleton(),
      },
    );
  }
}

class _KitReader extends ConsumerWidget {
  const _KitReader({required this.kit});

  final PressKit kit;

  Future<void> _downloadOne(
    BuildContext context,
    WidgetRef ref,
    PressKitImage image,
  ) async {
    final kitId = kit.id;
    if (kitId == null) return;
    final opener = ref.read(kitFileOpenerProvider);
    await runAction(context, () async {
      final file = await ref
          .read(pressRepositoryProvider)
          .kitDownload(kitId, image.id);
      await opener(Uri.parse(file.url));
    }, failureText: context.l10n.pressKitDownloadFailed);
  }

  Future<void> _downloadAll(BuildContext context, WidgetRef ref) async {
    final kitId = kit.id;
    if (kitId == null) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final origin = shareOrigin(context);
    KitDownloads? files;
    final ok = await runAction(context, () async {
      files = await ref.read(pressRepositoryProvider).kitDownloads(kitId);
    }, failureText: l10n.pressKitDownloadFailed);
    final all = files;
    if (!ok || all == null || all.files.isEmpty) return;
    final text = <String>[
      for (final file in all.files) '${file.filename} ${file.url}',
    ].join('\n');
    try {
      await SharePlus.instance.share(
        ShareParams(text: text, sharePositionOrigin: origin),
      );
    } on Object {
      await Clipboard.setData(ClipboardData(text: text));
      showAppToastOn(
        messenger,
        l10n.pressKitDownloadsCopied,
        kind: ToastKind.success,
      );
    }
  }

  Widget _strip(
    BuildContext context,
    WidgetRef ref,
    List<PressKitImage> images,
  ) => SizedBox(
    height: kit.downloadable
        ? 104 + AppSpaceTokens.s8 + AppIconButton.touchTarget
        : 104,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: images.length,
      separatorBuilder: (context, index) =>
          const SizedBox(width: AppSpaceTokens.s8),
      itemBuilder: (context, index) {
        final image = images[index];
        return SizedBox(
          width: 104,
          child: Column(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              SizedBox(
                width: 104,
                height: 104,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadiusTokens.sm),
                  child: image.url == null
                      ? const ColoredBox(color: AppFixedColors.imageWash)
                      : Image(
                          image: seedMediaImage(
                            image.url!,
                            width: ImageWidth.thumb,
                          ),
                          fit: BoxFit.cover,
                          semanticLabel: image.caption,
                        ),
                ),
              ),
              if (kit.downloadable)
                Button(
                  label: context.l10n.pressKitDownload,
                  kind: ButtonKind.secondary,
                  size: ButtonSize.sm,
                  expand: true,
                  onPressed: () => unawaited(_downloadOne(context, ref, image)),
                ),
            ],
          ),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final contact = kit.contact;
    final muted = context.appType.body.copyWith(
      color: context.appColors.textSecondary,
    );
    final hasFiles = kit.images.isNotEmpty || kit.lookbook.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      children: <Widget>[
        Text(kit.bio, style: context.appType.body),
        const SizedBox(height: AppSpaceTokens.s16),
        if (kit.downloadable && hasFiles)
          Button(
            label: l10n.pressKitDownloadAll,
            expand: true,
            onPressed: () => unawaited(_downloadAll(context, ref)),
          )
        else if (!kit.downloadable && hasFiles)
          Text(l10n.pressKitDownloadsLocked, style: muted),
        AppSectionHead(l10n.pressKitImages),
        if (kit.images.isEmpty)
          Text(l10n.pressKitImagesEmpty, style: muted)
        else
          _strip(context, ref, kit.images),
        AppSectionHead(l10n.pressKitLookbook),
        if (kit.lookbook.isEmpty)
          Text(l10n.pressKitLookbookEmpty, style: muted)
        else
          _strip(context, ref, kit.lookbook),
        const SizedBox(height: AppSpaceTokens.s16),
        if (contact != null) ...<Widget>[
          AppFlatRow(
            icon: AppIcons.user,
            title: contact.name,
            detail: contact.email,
            chevron: false,
          ),
          if (contact.phone.isNotEmpty)
            AppFlatRow(
              icon: AppIcons.mail,
              title: contact.phone,
              chevron: false,
            ),
        ] else if (kit.contactHeld)
          Text(
            l10n.pressKitContactHeld,
            style: context.appType.caption.copyWith(
              color: context.appColors.textSecondary,
            ),
          ),
      ],
    );
  }
}

class _KitEditor extends ConsumerStatefulWidget {
  const _KitEditor({
    required this.kit,
    required this.eventId,
    required this.keyName,
  });

  final PressKit kit;
  final String? eventId;
  final String keyName;

  @override
  ConsumerState<_KitEditor> createState() => _KitEditorState();
}

class _KitEditorState extends ConsumerState<_KitEditor> {
  late final TextEditingController _bio;
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late bool _published;
  late List<PressKitImage> _images;
  late List<PressKitImage> _lookbook;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final kit = widget.kit;
    _bio = TextEditingController(text: kit.bio);
    _name = TextEditingController(text: kit.contact?.name ?? '');
    _email = TextEditingController(text: kit.contact?.email ?? '');
    _phone = TextEditingController(text: kit.contact?.phone ?? '');
    _published = kit.published;
    _images = <PressKitImage>[...kit.images];
    _lookbook = <PressKitImage>[...kit.lookbook];
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[_bio, _name, _email, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final draft = PressKitDraft(
      bio: _bio.text.trim(),
      published: _published,
      contactName: _name.text.trim(),
      contactEmail: _email.text.trim(),
      contactPhone: _phone.text.trim(),
    );
    setState(() => _saving = true);
    final repo = ref.read(pressRepositoryProvider);
    final ok = await runAction(context, () async {
      if (widget.eventId case final id?) {
        await repo.saveEventKit(id, draft);
      } else {
        await repo.saveDesignerKit(draft);
      }
    }, failureText: l10n.pressKitSaveFailed);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      ref.invalidate(pressKitProvider(widget.keyName));
      showAppToast(context, l10n.pressKitSavedToast, kind: ToastKind.success);
    }
  }

  Future<void> _remove(PressKitImage image) async {
    final kitId = widget.kit.id;
    if (kitId == null) return;
    final ok = await runAction(
      context,
      () => ref.read(pressRepositoryProvider).removeKitImage(kitId, image.id),
    );
    if (ok && mounted) {
      setState(() {
        _images = <PressKitImage>[
          for (final i in _images)
            if (i.id != image.id) i,
        ];
        _lookbook = <PressKitImage>[
          for (final i in _lookbook)
            if (i.id != image.id) i,
        ];
      });
    }
  }

  Future<void> _addImage({
    PressKitImageKind kind = PressKitImageKind.photo,
  }) async {
    final kitId = widget.kit.id;
    if (kitId == null) return;
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: 1);
    if (picked.isEmpty || !mounted) return;
    final l10n = context.l10n;
    PressKitImage? added;
    var full = false;
    final ok = await runAction(context, () async {
      try {
        added = await ref
            .read(pressRepositoryProvider)
            .addKitImage(kitId, picked.first.url, kind: kind);
      } on Object catch (error) {
        if (error is! ApiFailure || error.code != 'kit_full') rethrow;
        full = true;
      }
    }, failureText: l10n.pressKitImageFailed);
    if (ok && full && mounted) {
      showAppToast(context, l10n.pressKitFull, kind: ToastKind.error);
    }
    if (ok && added != null && mounted) {
      setState(() {
        if (kind == PressKitImageKind.lookbook) {
          _lookbook = <PressKitImage>[..._lookbook, added!];
        } else {
          _images = <PressKitImage>[..._images, added!];
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      children: <Widget>[
        AppTextField(
          label: l10n.pressKitBio,
          hintText: l10n.fieldHintPressKitBio,
          controller: _bio,
          minLines: 4,
          maxLines: 8,
          maxLength: 1500,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.pressKitContactName,
          hintText: l10n.padRequestHintName,
          controller: _name,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.pressKitContactEmail,
          hintText: l10n.fieldHintEmail,
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.pressKitContactPhone,
          hintText: l10n.fieldHintPhone,
          controller: _phone,
          keyboardType: TextInputType.phone,
          enabled: !_saving,
        ),
        AppFlatRow.toggle(
          icon: AppIcons.eye,
          title: l10n.pressKitPublished,
          detail: l10n.pressKitPublishedMeta,
          value: _published,
          onChanged: _saving ? null : (v) => setState(() => _published = v),
        ),
        AppSectionHead(l10n.pressKitImages),
        if (_images.isEmpty)
          Text(
            l10n.pressKitImagesEmpty,
            style: context.appType.body.copyWith(
              color: context.appColors.textSecondary,
            ),
          )
        else
          for (final image in _images)
            AppFlatRow(
              icon: AppIcons.image,
              title: image.caption.isEmpty ? l10n.pressKitImage : image.caption,
              chevron: false,
              onPressed: () => unawaited(_remove(image)),
              detail: l10n.pressKitRemoveImage,
            ),
        AppFlatRow(
          icon: AppIcons.image,
          title: l10n.pressKitAddImage,
          onPressed: widget.kit.id == null || _saving
              ? null
              : () => unawaited(_addImage()),
        ),
        AppSectionHead(l10n.pressKitLookbook),
        if (_lookbook.isEmpty)
          Text(
            l10n.pressKitLookbookEmpty,
            style: context.appType.body.copyWith(
              color: context.appColors.textSecondary,
            ),
          )
        else
          for (final page in _lookbook)
            AppFlatRow(
              icon: AppIcons.image,
              title: page.caption.isEmpty
                  ? l10n.pressKitLookbookPage
                  : page.caption,
              chevron: false,
              onPressed: () => unawaited(_remove(page)),
              detail: l10n.pressKitRemoveImage,
            ),
        AppFlatRow(
          icon: AppIcons.image,
          title: l10n.pressKitAddLookbook,
          onPressed: widget.kit.id == null || _saving
              ? null
              : () => unawaited(_addImage(kind: PressKitImageKind.lookbook)),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: l10n.pressSave,
          expand: true,
          loading: _saving,
          onPressed: _saving ? null : () => unawaited(_save()),
        ),
      ],
    );
  }
}

/// The kit while it loads, in the reader's layout: the bio, Download All, the
/// Images and Lookbook strips of 104 px tiles and the contact rows.
class _KitSkeleton extends StatelessWidget {
  const _KitSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget strip() => SizedBox(
      height: 104,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 4,
        separatorBuilder: (context, index) =>
            const SizedBox(width: AppSpaceTokens.s8),
        itemBuilder: (context, index) => const Skeleton.block(
          width: 104,
          height: 104,
          radius: AppRadiusTokens.sm,
        ),
      ),
    );
    return ExcludeSemantics(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpaceTokens.s16),
        children: <Widget>[
          SkeletonText(style: context.appType.body, lines: 3),
          const SizedBox(height: AppSpaceTokens.s16),
          const SkeletonButton(),
          const AppSectionHeadSkeleton(width: 72),
          strip(),
          const AppSectionHeadSkeleton(width: 88),
          strip(),
          const SizedBox(height: AppSpaceTokens.s16),
          const AppFlatRowSkeleton(end: AppFlatSkeletonEnd.none),
        ],
      ),
    );
  }
}
