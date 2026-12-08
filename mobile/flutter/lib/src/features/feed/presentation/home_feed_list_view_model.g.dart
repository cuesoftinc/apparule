// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'home_feed_list_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The Home list of one tab (Following or For You): pages of cards from the
/// [FeedRepository], each page appended as the list nears its end. Engagement
/// mutations invalidate it through `EngagementActions`; it then reloads every
/// page already shown, so the list keeps its length.

@ProviderFor(HomeFeedList)
final homeFeedListProvider = HomeFeedListFamily._();

/// The Home list of one tab (Following or For You): pages of cards from the
/// [FeedRepository], each page appended as the list nears its end. Engagement
/// mutations invalidate it through `EngagementActions`; it then reloads every
/// page already shown, so the list keeps its length.
final class HomeFeedListProvider
    extends $AsyncNotifierProvider<HomeFeedList, HomeFeedPages> {
  /// The Home list of one tab (Following or For You): pages of cards from the
  /// [FeedRepository], each page appended as the list nears its end. Engagement
  /// mutations invalidate it through `EngagementActions`; it then reloads every
  /// page already shown, so the list keeps its length.
  HomeFeedListProvider._({
    required HomeFeedListFamily super.from,
    required FeedTab super.argument,
  }) : super(
         retry: null,
         name: r'homeFeedListProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$homeFeedListHash();

  @override
  String toString() {
    return r'homeFeedListProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  HomeFeedList create() => HomeFeedList();

  @override
  bool operator ==(Object other) {
    return other is HomeFeedListProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$homeFeedListHash() => r'06870a0e23ea03d3531dad24f64ca7b4014a0134';

/// The Home list of one tab (Following or For You): pages of cards from the
/// [FeedRepository], each page appended as the list nears its end. Engagement
/// mutations invalidate it through `EngagementActions`; it then reloads every
/// page already shown, so the list keeps its length.

final class HomeFeedListFamily extends $Family
    with
        $ClassFamilyOverride<
          HomeFeedList,
          AsyncValue<HomeFeedPages>,
          HomeFeedPages,
          FutureOr<HomeFeedPages>,
          FeedTab
        > {
  HomeFeedListFamily._()
    : super(
        retry: null,
        name: r'homeFeedListProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The Home list of one tab (Following or For You): pages of cards from the
  /// [FeedRepository], each page appended as the list nears its end. Engagement
  /// mutations invalidate it through `EngagementActions`; it then reloads every
  /// page already shown, so the list keeps its length.

  HomeFeedListProvider call(FeedTab tab) =>
      HomeFeedListProvider._(argument: tab, from: this);

  @override
  String toString() => r'homeFeedListProvider';
}

/// The Home list of one tab (Following or For You): pages of cards from the
/// [FeedRepository], each page appended as the list nears its end. Engagement
/// mutations invalidate it through `EngagementActions`; it then reloads every
/// page already shown, so the list keeps its length.

abstract class _$HomeFeedList extends $AsyncNotifier<HomeFeedPages> {
  late final _$args = ref.$arg as FeedTab;
  FeedTab get tab => _$args;

  FutureOr<HomeFeedPages> build(FeedTab tab);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<HomeFeedPages>, HomeFeedPages>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<HomeFeedPages>, HomeFeedPages>,
              AsyncValue<HomeFeedPages>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}

/// The story tray above the Home list: Live first, then Your Story, then the
/// designers the viewer follows. No LIVE ring where the deployment runs no
/// live, and no Your Story where no story can be made and none is up.

@ProviderFor(homeStoryTray)
final homeStoryTrayProvider = HomeStoryTrayProvider._();

/// The story tray above the Home list: Live first, then Your Story, then the
/// designers the viewer follows. No LIVE ring where the deployment runs no
/// live, and no Your Story where no story can be made and none is up.

final class HomeStoryTrayProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<StoryTrayEntry>>,
          List<StoryTrayEntry>,
          FutureOr<List<StoryTrayEntry>>
        >
    with
        $FutureModifier<List<StoryTrayEntry>>,
        $FutureProvider<List<StoryTrayEntry>> {
  /// The story tray above the Home list: Live first, then Your Story, then the
  /// designers the viewer follows. No LIVE ring where the deployment runs no
  /// live, and no Your Story where no story can be made and none is up.
  HomeStoryTrayProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'homeStoryTrayProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$homeStoryTrayHash();

  @$internal
  @override
  $FutureProviderElement<List<StoryTrayEntry>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<StoryTrayEntry>> create(Ref ref) {
    return homeStoryTray(ref);
  }
}

String _$homeStoryTrayHash() => r'166e9d1fdb74a6ac083b9b677e10434013a221fc';

/// The campaign behind a sponsored card.

@ProviderFor(feedAdCampaign)
final feedAdCampaignProvider = FeedAdCampaignFamily._();

/// The campaign behind a sponsored card.

final class FeedAdCampaignProvider
    extends
        $FunctionalProvider<AsyncValue<Campaign>, Campaign, FutureOr<Campaign>>
    with $FutureModifier<Campaign>, $FutureProvider<Campaign> {
  /// The campaign behind a sponsored card.
  FeedAdCampaignProvider._({
    required FeedAdCampaignFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'feedAdCampaignProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$feedAdCampaignHash();

  @override
  String toString() {
    return r'feedAdCampaignProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<Campaign> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<Campaign> create(Ref ref) {
    final argument = this.argument as String;
    return feedAdCampaign(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is FeedAdCampaignProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$feedAdCampaignHash() => r'3d118965866f48319e86056ddf9d1fc0d5b58c70';

/// The campaign behind a sponsored card.

final class FeedAdCampaignFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<Campaign>, String> {
  FeedAdCampaignFamily._()
    : super(
        retry: null,
        name: r'feedAdCampaignProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The campaign behind a sponsored card.

  FeedAdCampaignProvider call(String id) =>
      FeedAdCampaignProvider._(argument: id, from: this);

  @override
  String toString() => r'feedAdCampaignProvider';
}

/// Whether any notification is unread: the bell's dot. A kind the
/// deployment does not run never dots it.

@ProviderFor(homeUnreadNotifications)
final homeUnreadNotificationsProvider = HomeUnreadNotificationsProvider._();

/// Whether any notification is unread: the bell's dot. A kind the
/// deployment does not run never dots it.

final class HomeUnreadNotificationsProvider
    extends $FunctionalProvider<AsyncValue<bool>, bool, FutureOr<bool>>
    with $FutureModifier<bool>, $FutureProvider<bool> {
  /// Whether any notification is unread: the bell's dot. A kind the
  /// deployment does not run never dots it.
  HomeUnreadNotificationsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'homeUnreadNotificationsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$homeUnreadNotificationsHash();

  @$internal
  @override
  $FutureProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<bool> create(Ref ref) {
    return homeUnreadNotifications(ref);
  }
}

String _$homeUnreadNotificationsHash() =>
    r'a540c8dfa8b77607b7eadce0fad9bc87b1e41516';
