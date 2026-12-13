import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_avatar.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// C9 — edit profile (canvas 532:2): the profile photo (the large avatar with
/// its Change Photo action, saved the moment it is chosen), display name, bio
/// (designer accounts ONLY, following web: web has no account-level bio
/// edit, the bio is the C9 designer meta line), and the optional X-10 tier-1
/// profile location ("used to recommend nearby designers", pages.md B7) —
/// the same label + field + helper form idiom as the C13 create-designer
/// frame. The country is the person's own pick from `GET /countries` (the
/// account's, when it has one; a first city or state takes the phone's
/// region), and a city or state waits for one before Save. Username and email
/// are Google-identity facts and not editable here.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final TextEditingController _displayName = TextEditingController();
  final TextEditingController _bio = TextEditingController();
  final TextEditingController _city = TextEditingController();
  final TextEditingController _state = TextEditingController();
  String? _country;
  bool _countryChosen = false;
  bool _hydrated = false;
  bool _saving = false;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    // The display-name gate (D54) re-evaluates per keystroke. Deferred a
    // frame because hydration writes the controller during the first
    // build (setState mid-build is illegal there).
    void rebuild() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }

    _displayName.addListener(rebuild);
    // A city or state needs a country before Save.
    _city.addListener(rebuild);
    _state.addListener(rebuild);
  }

  @override
  void dispose() {
    _displayName.dispose();
    _bio.dispose();
    _city.dispose();
    _state.dispose();
    super.dispose();
  }

  void _hydrate(Profile profile) {
    if (_hydrated) return;
    _hydrated = true;
    _displayName.text = profile.displayName;
    _bio.text = profile.bio ?? '';
    _city.text = profile.location?.city ?? '';
    _state.text = profile.location?.state ?? '';
    final country = profile.location?.country.trim() ?? '';
    _country = country.isEmpty ? null : country.toUpperCase();
    _countryChosen = _country != null;
  }

  bool get _locationNamed =>
      _city.text.trim().isNotEmpty || _state.text.trim().isNotEmpty;

  /// The picked or saved country; a first city or state takes the phone's
  /// region until the person picks one, and none is assumed without it.
  String? _countryFor(String? region) {
    if (_country != null || _countryChosen || !_locationNamed) return _country;
    final code = region?.trim().toUpperCase() ?? '';
    return code.isEmpty ? null : code;
  }

  Future<void> _pickCountry() async {
    if (_picking) return;
    _picking = true;
    try {
      final countries = await readReference(ref, countriesProvider);
      if (!mounted) return;
      if (countries == null || countries.isEmpty) {
        // A failed read is asked again now, not on the backoff.
        ref.invalidate(countriesProvider);
        showAppToast(
          context,
          context.l10n.screenLoadFailed,
          kind: ToastKind.error,
        );
        return;
      }
      final picked = await showAppSelectSheet<String>(
        context,
        title: context.l10n.editProfileCountry,
        selected: _countryFor(ref.read(deviceRegionProvider)) ?? '',
        options: <AppSelectOption<String>>[
          // No country: with no city or state either, the location goes.
          AppSelectOption<String>(
            value: '',
            label: context.l10n.editProfileCountryNone,
          ),
          for (final country in countries)
            AppSelectOption<String>(value: country.code, label: country.name),
        ],
      );
      if (picked != null && mounted) {
        setState(() {
          _country = picked.isEmpty ? null : picked;
          _countryChosen = true;
        });
      }
    } finally {
      _picking = false;
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    // CLASS 4: a failed save toasts and keeps the form; the screen pops
    // only after the repository accepted the edit.
    final ok = await runAction(
      context,
      () => ref
          .read(editProfileViewModelProvider.notifier)
          .save(
            displayName: _displayName.text,
            bio: _bio.text,
            city: _city.text,
            state: _state.text,
            country: _countryFor(ref.read(deviceRegionProvider)),
          ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      if (PaneBack.close(context)) return;
      if (context.canPop()) {
        context.pop();
      } else {
        // Deep-linked with an empty stack: back to the profile tab.
        const ProfileRoute().go(context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(editProfileViewModelProvider);
    // Bio is a designer-surface field (C9 designer meta line) — regular
    // accounts carry no bio edit, matching web.
    final isDesigner =
        ref.watch(signedInViewerProvider).value?.isDesigner ?? false;
    final profile = state.value;
    // D54: a cleared display name never persists — the CTA disarms (web
    // "Display name is required" parity).
    final country = _countryFor(ref.watch(deviceRegionProvider));
    final canSave =
        !_hydrated ||
        (_displayName.text.trim().isNotEmpty &&
            (!_locationNamed || country != null));
    final wide = isYouWide(context);
    final inline = wide && !PaneBack.inPane(context);
    final save = profile == null
        ? null
        : Button(
            label: l10n.editProfileSave,
            loading: _saving,
            expand: true,
            onPressed: canSave ? _save : null,
          );
    final page = AppScreen(
      surface: true,
      heading: l10n.profileEditProfile,
      backLabel: l10n.settingsBack,
      onBack: () {
        if (PaneBack.close(context)) return;
        if (context.canPop()) {
          context.pop();
        } else {
          const ProfileRoute().go(context);
        }
      },
      body: Builder(
        builder: (context) => switch (state) {
          AsyncData(:final value?) => _EditForm(
            profile: value,
            displayName: _displayName,
            bio: _bio,
            city: _city,
            state: _state,
            countryName: country == null
                ? null
                : countryByCode(
                        ref.watch(countriesProvider).value,
                        country,
                      )?.name ??
                      country,
            onCountry: () => unawaited(_pickCountry()),
            showBio: isDesigner,
            onHydrate: _hydrate,
            wide: wide,
            save: inline && save != null
                ? youInlineActions(<Widget>[save])
                : null,
          ),
          AsyncData() => Center(child: Text(l10n.profileSignedOut)),
          AsyncError() => YouLoadFailed(
            message: l10n.screenLoadFailed,
            retryLabel: l10n.screenRetry,
            onRetry: () => ref.invalidate(editProfileViewModelProvider),
          ),
          _ => _EditFormLayout(
            photo: const _PhotoSkeleton(),
            name: const SkeletonField(helper: true),
            bio: isDesigner ? const SkeletonField(helper: true) : null,
            city: const SkeletonField(),
            state: const SkeletonField(),
            country: const SkeletonField(helper: true),
            wide: wide,
            save: inline
                ? youInlineActions(const <Widget>[SkeletonButton()])
                : null,
          ),
        },
      ),
      // An iPad window: Save directly under the fields at its designed size;
      // a phone puts it in the top bar as the check.
      actions: state.hasError
          ? const <Widget>[]
          : youActions(context, <Widget>[
              if (save != null && !(inline && state is AsyncData)) save,
            ]),
    );
    // An iPad window (C84): the phone page itself, its fields in columns
    // across the page, on the region's margins (the Settings pane already
    // places it).
    return wide && !PaneBack.inPane(context)
        // The form's own sides are the 20 page margin.
        ? YouInset(child: page)
        : page;
  }
}

/// The photo before the account loads: the 96 avatar over the Change Photo
/// link's 44 slot.
class _PhotoSkeleton extends StatelessWidget {
  const _PhotoSkeleton();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Skeleton.block(
          width: AvatarSize.s96.dimension,
          height: AvatarSize.s96.dimension,
          round: true,
        ),
        const SizedBox(height: AppSpaceTokens.s4),
        SizedBox(
          height: AppIconButton.touchTarget,
          child: Center(
            child: SkeletonTextLine(
              style: context.appType.bodyStrong,
              width: 100,
            ),
          ),
        ),
      ],
    ),
  );
}

class _EditForm extends StatelessWidget {
  const _EditForm({
    required this.profile,
    required this.displayName,
    required this.bio,
    required this.city,
    required this.state,
    required this.countryName,
    required this.onCountry,
    required this.showBio,
    required this.onHydrate,
    this.wide = false,
    this.save,
  });

  /// An iPad window: the fields in columns.
  final bool wide;

  /// Save directly under the fields (an iPad window outside the Settings
  /// pane), instead of pinned at the window's foot.
  final Widget? save;

  final Profile profile;
  final TextEditingController displayName;
  final TextEditingController bio;
  final TextEditingController city;
  final TextEditingController state;

  /// The picked country's name; null shows the select's hint.
  final String? countryName;
  final VoidCallback onCountry;

  /// Designer accounts only — non-designers save their hydrated bio
  /// back unchanged.
  final bool showBio;

  final ValueChanged<Profile> onHydrate;

  @override
  Widget build(BuildContext context) {
    onHydrate(profile);
    final l10n = context.l10n;

    const gap = SizedBox(height: AppLayoutTokens.blockGap);
    final name = AppTextField(
      label: l10n.editProfileDisplayName,
      hintText: l10n.fieldHintDisplayName,
      controller: displayName,
      helperText: l10n.editProfileDisplayNameHelper,
      textInputAction: TextInputAction.next,
    );
    final bioField = AppTextField(
      label: l10n.editProfileBio,
      controller: bio,
      hintText: l10n.editProfileBioHint,
      helperText: l10n.editProfileBioHelper,
      textInputAction: TextInputAction.next,
    );
    final cityField = AppTextField(
      label: l10n.editProfileCity,
      hintText: l10n.padRequestHintCity,
      controller: city,
      textInputAction: TextInputAction.next,
    );
    final stateField = AppTextField(
      label: l10n.editProfileState,
      hintText: l10n.fieldHintState,
      controller: state,
      textInputAction: TextInputAction.done,
    );
    final countryField = AppSelectField(
      label: l10n.editProfileCountry,
      value: countryName,
      hintText: l10n.editProfileCountryHint,
      helperText: l10n.editProfileLocationHelper,
      onPressed: onCountry,
    );
    return _EditFormLayout(
      photo: EditProfileAvatar(profile: profile),
      name: name,
      bio: showBio ? bioField : null,
      city: cityField,
      state: stateField,
      country: countryField,
      wide: wide,
      save: save,
    );
  }
}

/// The edit form's layout, shared by the loaded form and its loading
/// drawing, so a field sits where its bone did: the photo, then the fields
/// stacked on a phone, or in two groups across an iPad window.
class _EditFormLayout extends StatelessWidget {
  const _EditFormLayout({
    required this.photo,
    required this.name,
    required this.city,
    required this.state,
    required this.country,
    required this.wide,
    this.bio,
    this.save,
  });

  final Widget photo;
  final Widget name;
  final Widget? bio;
  final Widget city;
  final Widget state;
  final Widget country;
  final bool wide;
  final Widget? save;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppLayoutTokens.blockGap);
    final padding = appScrollPadding(
      context,
      const EdgeInsets.fromLTRB(
        AppLayoutTokens.pageMargin,
        AppSpaceTokens.s8,
        AppLayoutTokens.pageMargin,
        AppSpaceTokens.s24,
      ),
    );
    final photo = Padding(
      padding: const EdgeInsets.only(bottom: AppLayoutTokens.blockGap),
      child: this.photo,
    );
    if (!wide) {
      return ListView(
        padding: padding,
        children: <Widget>[
          photo,
          name,
          gap,
          if (bio != null) ...<Widget>[bio!, gap],
          city,
          gap,
          state,
          gap,
          country,
          const AppScreenTail(),
        ],
      );
    }
    // An iPad window: the profile's own fields and its location as two
    // groups, side by side where both keep 300 (tops aligned, each group's
    // rows its own), else one over the other; City and State share a row.
    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayoutTokens.blockGap,
      children: <Widget>[name, ?bio],
    );
    final location = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayoutTokens.blockGap,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppLayoutTokens.blockGap,
          children: <Widget>[
            Expanded(child: city),
            Expanded(child: state),
          ],
        ),
        country,
      ],
    );
    return ListView(
      padding: padding,
      children: <Widget>[
        photo,
        LayoutBuilder(
          builder: (context, box) {
            final min = YouMetrics.scaledMin(context, 300);
            if (box.maxWidth < 2 * min + AppSpaceTokens.s24) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppLayoutTokens.blockGap,
                children: <Widget>[about, location],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s24,
              children: <Widget>[
                Expanded(child: about),
                Expanded(child: location),
              ],
            );
          },
        ),
        ?save,
        const AppScreenTail(),
      ],
    );
  }
}
