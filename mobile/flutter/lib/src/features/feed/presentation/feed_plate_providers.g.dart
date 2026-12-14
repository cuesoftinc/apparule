// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'feed_plate_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The city under a designer's name on a feed look (Figma `Designer Row`);
/// `null` when the profile has no locality.

@ProviderFor(designerLocality)
final designerLocalityProvider = DesignerLocalityFamily._();

/// The city under a designer's name on a feed look (Figma `Designer Row`);
/// `null` when the profile has no locality.

final class DesignerLocalityProvider
    extends $FunctionalProvider<AsyncValue<String?>, String?, FutureOr<String?>>
    with $FutureModifier<String?>, $FutureProvider<String?> {
  /// The city under a designer's name on a feed look (Figma `Designer Row`);
  /// `null` when the profile has no locality.
  DesignerLocalityProvider._({
    required DesignerLocalityFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'designerLocalityProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$designerLocalityHash();

  @override
  String toString() {
    return r'designerLocalityProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String?> create(Ref ref) {
    final argument = this.argument as String;
    return designerLocality(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is DesignerLocalityProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$designerLocalityHash() => r'efb842406b7e7d54573a7c062bb13192ac9105c5';

/// The city under a designer's name on a feed look (Figma `Designer Row`);
/// `null` when the profile has no locality.

final class DesignerLocalityFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<String?>, String> {
  DesignerLocalityFamily._()
    : super(
        retry: null,
        name: r'designerLocalityProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The city under a designer's name on a feed look (Figma `Designer Row`);
  /// `null` when the profile has no locality.

  DesignerLocalityProvider call(String username) =>
      DesignerLocalityProvider._(argument: username, from: this);

  @override
  String toString() => r'designerLocalityProvider';
}

/// The Fit Badge detail ("Bust 36.5 in · Shoulder 15.0 in") read off the
/// viewer's own vault; `null` when the vault holds no bust, chest or
/// shoulder yet, so the badge is left off rather than invented. Read from
/// the vault Home already holds ([vaultViewModelProvider]), so a launch
/// reads the vault once (N250) and a saved measurement updates the badge.

@ProviderFor(feedFitDetail)
final feedFitDetailProvider = FeedFitDetailProvider._();

/// The Fit Badge detail ("Bust 36.5 in · Shoulder 15.0 in") read off the
/// viewer's own vault; `null` when the vault holds no bust, chest or
/// shoulder yet, so the badge is left off rather than invented. Read from
/// the vault Home already holds ([vaultViewModelProvider]), so a launch
/// reads the vault once (N250) and a saved measurement updates the badge.

final class FeedFitDetailProvider
    extends $FunctionalProvider<AsyncValue<String?>, String?, FutureOr<String?>>
    with $FutureModifier<String?>, $FutureProvider<String?> {
  /// The Fit Badge detail ("Bust 36.5 in · Shoulder 15.0 in") read off the
  /// viewer's own vault; `null` when the vault holds no bust, chest or
  /// shoulder yet, so the badge is left off rather than invented. Read from
  /// the vault Home already holds ([vaultViewModelProvider]), so a launch
  /// reads the vault once (N250) and a saved measurement updates the badge.
  FeedFitDetailProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'feedFitDetailProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$feedFitDetailHash();

  @$internal
  @override
  $FutureProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String?> create(Ref ref) {
    return feedFitDetail(ref);
  }
}

String _$feedFitDetailHash() => r'25ef110cd18c48e8313fdaacb55ced48cd827028';
