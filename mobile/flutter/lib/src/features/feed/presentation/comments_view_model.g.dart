// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'comments_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// C11's ViewModel — a post's comments. Posting appends the viewer's row
/// at once and sends in the background through the `EngagementActions`
/// façade (count ticks up everywhere, a failed send removes the row and
/// the count again); the comment heart flips at once and sends only the
/// wanted state, so rapid taps settle on the last one.

@ProviderFor(CommentsViewModel)
final commentsViewModelProvider = CommentsViewModelFamily._();

/// C11's ViewModel — a post's comments. Posting appends the viewer's row
/// at once and sends in the background through the `EngagementActions`
/// façade (count ticks up everywhere, a failed send removes the row and
/// the count again); the comment heart flips at once and sends only the
/// wanted state, so rapid taps settle on the last one.
final class CommentsViewModelProvider
    extends $AsyncNotifierProvider<CommentsViewModel, List<PostComment>> {
  /// C11's ViewModel — a post's comments. Posting appends the viewer's row
  /// at once and sends in the background through the `EngagementActions`
  /// façade (count ticks up everywhere, a failed send removes the row and
  /// the count again); the comment heart flips at once and sends only the
  /// wanted state, so rapid taps settle on the last one.
  CommentsViewModelProvider._({
    required CommentsViewModelFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'commentsViewModelProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$commentsViewModelHash();

  @override
  String toString() {
    return r'commentsViewModelProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  CommentsViewModel create() => CommentsViewModel();

  @override
  bool operator ==(Object other) {
    return other is CommentsViewModelProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$commentsViewModelHash() => r'efb772afcb17893a88feccf0dcd5df75d9ba978b';

/// C11's ViewModel — a post's comments. Posting appends the viewer's row
/// at once and sends in the background through the `EngagementActions`
/// façade (count ticks up everywhere, a failed send removes the row and
/// the count again); the comment heart flips at once and sends only the
/// wanted state, so rapid taps settle on the last one.

final class CommentsViewModelFamily extends $Family
    with
        $ClassFamilyOverride<
          CommentsViewModel,
          AsyncValue<List<PostComment>>,
          List<PostComment>,
          FutureOr<List<PostComment>>,
          String
        > {
  CommentsViewModelFamily._()
    : super(
        retry: null,
        name: r'commentsViewModelProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// C11's ViewModel — a post's comments. Posting appends the viewer's row
  /// at once and sends in the background through the `EngagementActions`
  /// façade (count ticks up everywhere, a failed send removes the row and
  /// the count again); the comment heart flips at once and sends only the
  /// wanted state, so rapid taps settle on the last one.

  CommentsViewModelProvider call(String postId) =>
      CommentsViewModelProvider._(argument: postId, from: this);

  @override
  String toString() => r'commentsViewModelProvider';
}

/// C11's ViewModel — a post's comments. Posting appends the viewer's row
/// at once and sends in the background through the `EngagementActions`
/// façade (count ticks up everywhere, a failed send removes the row and
/// the count again); the comment heart flips at once and sends only the
/// wanted state, so rapid taps settle on the last one.

abstract class _$CommentsViewModel extends $AsyncNotifier<List<PostComment>> {
  late final _$args = ref.$arg as String;
  String get postId => _$args;

  FutureOr<List<PostComment>> build(String postId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<PostComment>>, List<PostComment>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<PostComment>>, List<PostComment>>,
              AsyncValue<List<PostComment>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
