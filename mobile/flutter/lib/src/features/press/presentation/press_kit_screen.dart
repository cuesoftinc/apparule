import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/press_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
        _ => const LiveRowsSkeleton(),
      },
    );
  }
}

class _KitReader extends StatelessWidget {
  const _KitReader({required this.kit});

  final PressKit kit;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final contact = kit.contact;
    return ListView(
      padding: const EdgeInsets.all(AppSpaceTokens.s16),
      children: <Widget>[
        Text(kit.bio, style: context.appType.body),
        const SizedBox(height: AppSpaceTokens.s16),
        AppSectionHead(l10n.pressKitImages),
        if (kit.images.isEmpty)
          Text(
            l10n.pressKitImagesEmpty,
            style: context.appType.body.copyWith(
              color: context.appColors.textSecondary,
            ),
          )
        else
          SizedBox(
            height: 104,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kit.images.length,
              separatorBuilder: (context, index) =>
                  const SizedBox(width: AppSpaceTokens.s8),
              itemBuilder: (context, index) {
                final image = kit.images[index];
                return SizedBox(
                  width: 104,
                  height: 104,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadiusTokens.sm),
                    child: image.url == null
                        ? const ColoredBox(color: AppFixedColors.imageWash)
                        : Image.network(
                            image.url!,
                            fit: BoxFit.cover,
                            semanticLabel: image.caption,
                          ),
                  ),
                );
              },
            ),
          ),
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
      setState(
        () => _images = <PressKitImage>[
          for (final i in _images)
            if (i.id != image.id) i,
        ],
      );
    }
  }

  Future<void> _addImage() async {
    final kitId = widget.kit.id;
    if (kitId == null) return;
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: 1);
    if (picked.isEmpty || !mounted) return;
    PressKitImage? added;
    final ok = await runAction(context, () async {
      added = await ref
          .read(pressRepositoryProvider)
          .addKitImage(kitId, picked.first.url);
    }, failureText: context.l10n.pressKitImageFailed);
    if (ok && added != null && mounted) {
      setState(() => _images = <PressKitImage>[..._images, added!]);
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
          controller: _bio,
          minLines: 4,
          maxLines: 8,
          maxLength: 1500,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.pressKitContactName,
          controller: _name,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.pressKitContactEmail,
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          enabled: !_saving,
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        AppTextField(
          label: l10n.pressKitContactPhone,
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
