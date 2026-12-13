// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'composer_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// C15's orchestration point — the one place the composer meets the
/// measurement and profile repositories (ViewModels orchestrate;
/// repositories never reference each other, mobile-implementation.md §3).
/// Post mutations themselves route through the `EngagementActions`
/// façade (CLASS 1), never from here.

@ProviderFor(composerContext)
final composerContextProvider = ComposerContextProvider._();

/// C15's orchestration point — the one place the composer meets the
/// measurement and profile repositories (ViewModels orchestrate;
/// repositories never reference each other, mobile-implementation.md §3).
/// Post mutations themselves route through the `EngagementActions`
/// façade (CLASS 1), never from here.

final class ComposerContextProvider
    extends
        $FunctionalProvider<
          AsyncValue<ComposerContext>,
          ComposerContext,
          FutureOr<ComposerContext>
        >
    with $FutureModifier<ComposerContext>, $FutureProvider<ComposerContext> {
  /// C15's orchestration point — the one place the composer meets the
  /// measurement and profile repositories (ViewModels orchestrate;
  /// repositories never reference each other, mobile-implementation.md §3).
  /// Post mutations themselves route through the `EngagementActions`
  /// façade (CLASS 1), never from here.
  ComposerContextProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'composerContextProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$composerContextHash();

  @$internal
  @override
  $FutureProviderElement<ComposerContext> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<ComposerContext> create(Ref ref) {
    return composerContext(ref);
  }
}

String _$composerContextHash() => r'1900b9ea144f9de92f96c25169f6ccae648f81ea';

/// The composer's tag suggestion and the poster's edits to it. The photos
/// are suggested once each time the picked set changes, never per keystroke
/// of the caption; a suggestion that fails or answers nothing leaves the
/// poster the audience choice and the vocabulary, and never blocks the
/// publish. A choice the poster made (an audience, a tag added or removed)
/// outlives the next suggestion.

@ProviderFor(ComposerTags)
final composerTagsProvider = ComposerTagsProvider._();

/// The composer's tag suggestion and the poster's edits to it. The photos
/// are suggested once each time the picked set changes, never per keystroke
/// of the caption; a suggestion that fails or answers nothing leaves the
/// poster the audience choice and the vocabulary, and never blocks the
/// publish. A choice the poster made (an audience, a tag added or removed)
/// outlives the next suggestion.
final class ComposerTagsProvider
    extends $NotifierProvider<ComposerTags, ComposerTagsState> {
  /// The composer's tag suggestion and the poster's edits to it. The photos
  /// are suggested once each time the picked set changes, never per keystroke
  /// of the caption; a suggestion that fails or answers nothing leaves the
  /// poster the audience choice and the vocabulary, and never blocks the
  /// publish. A choice the poster made (an audience, a tag added or removed)
  /// outlives the next suggestion.
  ComposerTagsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'composerTagsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$composerTagsHash();

  @$internal
  @override
  ComposerTags create() => ComposerTags();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ComposerTagsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ComposerTagsState>(value),
    );
  }
}

String _$composerTagsHash() => r'66e23969721600845d2dc601d609289222e5faff';

/// The composer's tag suggestion and the poster's edits to it. The photos
/// are suggested once each time the picked set changes, never per keystroke
/// of the caption; a suggestion that fails or answers nothing leaves the
/// poster the audience choice and the vocabulary, and never blocks the
/// publish. A choice the poster made (an audience, a tag added or removed)
/// outlives the next suggestion.

abstract class _$ComposerTags extends $Notifier<ComposerTagsState> {
  ComposerTagsState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ComposerTagsState, ComposerTagsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ComposerTagsState, ComposerTagsState>,
              ComposerTagsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
