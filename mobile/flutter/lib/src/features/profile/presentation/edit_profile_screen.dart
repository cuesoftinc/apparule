import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header_page.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton_form.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/you_layout.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// C9 — edit profile (canvas 532:2): display name, bio (designer
/// accounts ONLY, following web: web has no
/// account-level bio edit, the bio is the C9 designer meta line), and
/// the optional X-10 tier-1 profile location ("used to recommend nearby
/// designers", pages.md B7) — the same label + field + helper form
/// idiom as the C13 create-designer frame. Username and email are
/// Google-identity facts and not editable here.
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
  bool _hydrated = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // The display-name gate (D54) re-evaluates per keystroke. Deferred a
    // frame because hydration writes the controller during the first
    // build (setState mid-build is illegal there).
    _displayName.addListener(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    });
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
        ref.watch(designerStatusProvider).value?.enabled ?? false;
    final profile = state.value;
    // D54: a cleared display name never persists — the CTA disarms (web
    // "Display name is required" parity).
    final canSave = _displayName.text.trim().isNotEmpty || !_hydrated;
    void back() {
      if (PaneBack.close(context)) return;
      if (context.canPop()) {
        context.pop();
      } else {
        const ProfileRoute().go(context);
      }
    }

    // An iPad window (outside the Settings pane): the form beside the
    // account's own photo (C84).
    if (isYouFormWide(context)) {
      return YouFormPage(
        media: profile == null
            ? const SizedBox.expand()
            : YouAccountMedia(
                name: profile.displayName,
                username: profile.username,
                image: seedMediaImageOrNull(profile.avatarUrl),
              ),
        title: l10n.profileEditProfile,
        backLabel: l10n.settingsBack,
        onBack: back,
        // The account card beside it names the profile; the lead is the
        // sign-in address the edits belong to.
        lead: profile == null
            ? YouLead(heading: l10n.profileEditProfile)
            : AppPageLead(subtitle: profile.email),
        fields: switch (state) {
          AsyncData(:final value?) => _EditForm(
            profile: value,
            displayName: _displayName,
            bio: _bio,
            city: _city,
            state: _state,
            showBio: isDesigner,
            onHydrate: _hydrate,
            wide: true,
          ),
          AsyncData() => Text(l10n.profileSignedOut),
          AsyncError() => AppLoadFailed(
            message: l10n.screenLoadFailed,
            retryLabel: l10n.screenRetry,
            onRetry: () => ref.invalidate(editProfileViewModelProvider),
          ),
          _ => const SkeletonForm(),
        },
        actions: <Widget>[
          if (profile == null && state.isLoading)
            const SkeletonButton()
          else if (profile != null)
            Button(
              label: l10n.editProfileSave,
              loading: _saving,
              expand: true,
              onPressed: canSave ? _save : null,
            ),
        ],
      );
    }

    return AppHeaderPage(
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
      body: switch (state) {
        AsyncData(:final value?) => _EditForm(
          profile: value,
          displayName: _displayName,
          bio: _bio,
          city: _city,
          state: _state,
          showBio: isDesigner,
          onHydrate: _hydrate,
        ),
        AsyncData() => Center(child: Text(l10n.profileSignedOut)),
        AsyncError() => AppLoadFailed(
          message: l10n.screenLoadFailed,
          retryLabel: l10n.screenRetry,
          onRetry: () => ref.invalidate(editProfileViewModelProvider),
        ),
        _ => ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: appScrollPadding(
            context,
            const EdgeInsets.fromLTRB(
              AppSpaceTokens.s20,
              AppSpaceTokens.s8,
              AppSpaceTokens.s20,
              AppSpaceTokens.s24,
            ),
          ),
          children: const <Widget>[SkeletonForm()],
        ),
      },
      actions: <Widget>[
        if (profile == null && state.isLoading)
          const SkeletonButton()
        else if (profile != null)
          Button(
            label: l10n.editProfileSave,
            loading: _saving,
            expand: true,
            onPressed: canSave ? _save : null,
          ),
      ],
    );
  }
}

class _EditForm extends StatelessWidget {
  const _EditForm({
    required this.profile,
    required this.displayName,
    required this.bio,
    required this.city,
    required this.state,
    required this.showBio,
    required this.onHydrate,
    this.wide = false,
  });

  /// The whole-screen iPad form: the fields alone, the page scrolls them.
  final bool wide;

  final Profile profile;
  final TextEditingController displayName;
  final TextEditingController bio;
  final TextEditingController city;
  final TextEditingController state;

  /// Designer accounts only — non-designers save their hydrated bio
  /// back unchanged.
  final bool showBio;

  final ValueChanged<Profile> onHydrate;

  @override
  Widget build(BuildContext context) {
    onHydrate(profile);
    final l10n = context.l10n;

    const gap = SizedBox(height: AppSpaceTokens.s16);
    final fields = <Widget>[
      AppTextField(
        label: l10n.editProfileDisplayName,
        controller: displayName,
        helperText: l10n.editProfileDisplayNameHelper,
        textInputAction: TextInputAction.next,
      ),
      gap,
      if (showBio) ...<Widget>[
        AppTextField(
          label: l10n.editProfileBio,
          controller: bio,
          hintText: l10n.editProfileBioHint,
          helperText: l10n.editProfileBioHelper,
          textInputAction: TextInputAction.next,
        ),
        gap,
      ],
      AppTextField(
        label: l10n.editProfileCity,
        controller: city,
        textInputAction: TextInputAction.next,
      ),
      gap,
      AppTextField(
        label: l10n.editProfileState,
        controller: state,
        helperText: l10n.editProfileLocationHelper,
        textInputAction: TextInputAction.done,
      ),
    ];
    if (wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: fields,
      );
    }
    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s8,
          AppSpaceTokens.s20,
          AppSpaceTokens.s24,
        ),
      ),
      children: fields,
    );
  }
}
