// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'post.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$PostDesigner {

 String get id; String get username; String get displayName;/// Seed-relative media URL (`/demo/...`) — resolved to an image
/// provider by `seedMediaImage` (core/utils); `null` renders initials.
 String? get avatarUrl; bool get verified;/// The designer's city, for the Discover city filter.
 String? get locality;
/// Create a copy of PostDesigner
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PostDesignerCopyWith<PostDesigner> get copyWith => _$PostDesignerCopyWithImpl<PostDesigner>(this as PostDesigner, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PostDesigner&&(identical(other.id, id) || other.id == id)&&(identical(other.username, username) || other.username == username)&&(identical(other.displayName, displayName) || other.displayName == displayName)&&(identical(other.avatarUrl, avatarUrl) || other.avatarUrl == avatarUrl)&&(identical(other.verified, verified) || other.verified == verified)&&(identical(other.locality, locality) || other.locality == locality));
}


@override
int get hashCode => Object.hash(runtimeType,id,username,displayName,avatarUrl,verified,locality);

@override
String toString() {
  return 'PostDesigner(id: $id, username: $username, displayName: $displayName, avatarUrl: $avatarUrl, verified: $verified, locality: $locality)';
}


}

/// @nodoc
abstract mixin class $PostDesignerCopyWith<$Res>  {
  factory $PostDesignerCopyWith(PostDesigner value, $Res Function(PostDesigner) _then) = _$PostDesignerCopyWithImpl;
@useResult
$Res call({
 String id, String username, String displayName, String? avatarUrl, bool verified, String? locality
});




}
/// @nodoc
class _$PostDesignerCopyWithImpl<$Res>
    implements $PostDesignerCopyWith<$Res> {
  _$PostDesignerCopyWithImpl(this._self, this._then);

  final PostDesigner _self;
  final $Res Function(PostDesigner) _then;

/// Create a copy of PostDesigner
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? username = null,Object? displayName = null,Object? avatarUrl = freezed,Object? verified = null,Object? locality = freezed,}) {
  return _then(PostDesigner(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,username: null == username ? _self.username : username // ignore: cast_nullable_to_non_nullable
as String,displayName: null == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String,avatarUrl: freezed == avatarUrl ? _self.avatarUrl : avatarUrl // ignore: cast_nullable_to_non_nullable
as String?,verified: null == verified ? _self.verified : verified // ignore: cast_nullable_to_non_nullable
as bool,locality: freezed == locality ? _self.locality : locality // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [PostDesigner].
extension PostDesignerPatterns on PostDesigner {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PostDesigner value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PostDesigner() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PostDesigner value)  $default,){
final _that = this;
switch (_that) {
case _PostDesigner():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PostDesigner value)?  $default,){
final _that = this;
switch (_that) {
case _PostDesigner() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String username,  String displayName,  String? avatarUrl,  bool verified,  String? locality)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PostDesigner() when $default != null:
return $default(_that.id,_that.username,_that.displayName,_that.avatarUrl,_that.verified,_that.locality);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String username,  String displayName,  String? avatarUrl,  bool verified,  String? locality)  $default,) {final _that = this;
switch (_that) {
case _PostDesigner():
return $default(_that.id,_that.username,_that.displayName,_that.avatarUrl,_that.verified,_that.locality);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String username,  String displayName,  String? avatarUrl,  bool verified,  String? locality)?  $default,) {final _that = this;
switch (_that) {
case _PostDesigner() when $default != null:
return $default(_that.id,_that.username,_that.displayName,_that.avatarUrl,_that.verified,_that.locality);case _:
  return null;

}
}

}

/// @nodoc


class _PostDesigner implements PostDesigner {
  const _PostDesigner({required this.id, required this.username, required this.displayName, this.avatarUrl, this.verified = false, this.locality});
  

@override final  String id;
@override final  String username;
@override final  String displayName;
/// Seed-relative media URL (`/demo/...`) — resolved to an image
/// provider by `seedMediaImage` (core/utils); `null` renders initials.
@override final  String? avatarUrl;
@override@JsonKey() final  bool verified;
/// The designer's city, for the Discover city filter.
@override final  String? locality;

/// Create a copy of PostDesigner
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PostDesignerCopyWith<_PostDesigner> get copyWith => __$PostDesignerCopyWithImpl<_PostDesigner>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PostDesigner&&(identical(other.id, id) || other.id == id)&&(identical(other.username, username) || other.username == username)&&(identical(other.displayName, displayName) || other.displayName == displayName)&&(identical(other.avatarUrl, avatarUrl) || other.avatarUrl == avatarUrl)&&(identical(other.verified, verified) || other.verified == verified)&&(identical(other.locality, locality) || other.locality == locality));
}


@override
int get hashCode => Object.hash(runtimeType,id,username,displayName,avatarUrl,verified,locality);

@override
String toString() {
  return 'PostDesigner(id: $id, username: $username, displayName: $displayName, avatarUrl: $avatarUrl, verified: $verified, locality: $locality)';
}


}

/// @nodoc
abstract mixin class _$PostDesignerCopyWith<$Res> implements $PostDesignerCopyWith<$Res> {
  factory _$PostDesignerCopyWith(_PostDesigner value, $Res Function(_PostDesigner) _then) = __$PostDesignerCopyWithImpl;
@override @useResult
$Res call({
 String id, String username, String displayName, String? avatarUrl, bool verified, String? locality
});




}
/// @nodoc
class __$PostDesignerCopyWithImpl<$Res>
    implements _$PostDesignerCopyWith<$Res> {
  __$PostDesignerCopyWithImpl(this._self, this._then);

  final _PostDesigner _self;
  final $Res Function(_PostDesigner) _then;

/// Create a copy of PostDesigner
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? username = null,Object? displayName = null,Object? avatarUrl = freezed,Object? verified = null,Object? locality = freezed,}) {
  return _then(_PostDesigner(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,username: null == username ? _self.username : username // ignore: cast_nullable_to_non_nullable
as String,displayName: null == displayName ? _self.displayName : displayName // ignore: cast_nullable_to_non_nullable
as String,avatarUrl: freezed == avatarUrl ? _self.avatarUrl : avatarUrl // ignore: cast_nullable_to_non_nullable
as String?,verified: null == verified ? _self.verified : verified // ignore: cast_nullable_to_non_nullable
as bool,locality: freezed == locality ? _self.locality : locality // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc
mixin _$PostMedia {

 String get url; String get altText;/// Smaller copies of [url] (the API's `variants`), narrowest first; a
/// slot loads the narrowest that covers it and falls back to [url].
 List<PictureRung> get rungs;
/// Create a copy of PostMedia
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PostMediaCopyWith<PostMedia> get copyWith => _$PostMediaCopyWithImpl<PostMedia>(this as PostMedia, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is PostMedia&&(identical(other.url, url) || other.url == url)&&(identical(other.altText, altText) || other.altText == altText)&&const DeepCollectionEquality().equals(other.rungs, rungs));
}


@override
int get hashCode => Object.hash(runtimeType,url,altText,const DeepCollectionEquality().hash(rungs));

@override
String toString() {
  return 'PostMedia(url: $url, altText: $altText, rungs: $rungs)';
}


}

/// @nodoc
abstract mixin class $PostMediaCopyWith<$Res>  {
  factory $PostMediaCopyWith(PostMedia value, $Res Function(PostMedia) _then) = _$PostMediaCopyWithImpl;
@useResult
$Res call({
 String url, String altText, List<PictureRung> rungs
});




}
/// @nodoc
class _$PostMediaCopyWithImpl<$Res>
    implements $PostMediaCopyWith<$Res> {
  _$PostMediaCopyWithImpl(this._self, this._then);

  final PostMedia _self;
  final $Res Function(PostMedia) _then;

/// Create a copy of PostMedia
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? url = null,Object? altText = null,Object? rungs = null,}) {
  return _then(PostMedia(
url: null == url ? _self.url : url // ignore: cast_nullable_to_non_nullable
as String,altText: null == altText ? _self.altText : altText // ignore: cast_nullable_to_non_nullable
as String,rungs: null == rungs ? _self.rungs : rungs // ignore: cast_nullable_to_non_nullable
as List<PictureRung>,
  ));
}

}


/// Adds pattern-matching-related methods to [PostMedia].
extension PostMediaPatterns on PostMedia {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _PostMedia value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _PostMedia() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _PostMedia value)  $default,){
final _that = this;
switch (_that) {
case _PostMedia():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _PostMedia value)?  $default,){
final _that = this;
switch (_that) {
case _PostMedia() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String url,  String altText,  List<PictureRung> rungs)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _PostMedia() when $default != null:
return $default(_that.url,_that.altText,_that.rungs);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String url,  String altText,  List<PictureRung> rungs)  $default,) {final _that = this;
switch (_that) {
case _PostMedia():
return $default(_that.url,_that.altText,_that.rungs);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String url,  String altText,  List<PictureRung> rungs)?  $default,) {final _that = this;
switch (_that) {
case _PostMedia() when $default != null:
return $default(_that.url,_that.altText,_that.rungs);case _:
  return null;

}
}

}

/// @nodoc


class _PostMedia implements PostMedia {
  const _PostMedia({required this.url, required this.altText,  List<PictureRung> rungs = const <PictureRung>[]}): _rungs = rungs;
  

@override final  String url;
@override final  String altText;
/// Smaller copies of [url] (the API's `variants`), narrowest first; a
/// slot loads the narrowest that covers it and falls back to [url].
 final  List<PictureRung> _rungs;
/// Smaller copies of [url] (the API's `variants`), narrowest first; a
/// slot loads the narrowest that covers it and falls back to [url].
@override@JsonKey() List<PictureRung> get rungs {
  if (_rungs is EqualUnmodifiableListView) return _rungs;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_rungs);
}


/// Create a copy of PostMedia
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PostMediaCopyWith<_PostMedia> get copyWith => __$PostMediaCopyWithImpl<_PostMedia>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _PostMedia&&(identical(other.url, url) || other.url == url)&&(identical(other.altText, altText) || other.altText == altText)&&const DeepCollectionEquality().equals(other._rungs, _rungs));
}


@override
int get hashCode => Object.hash(runtimeType,url,altText,const DeepCollectionEquality().hash(_rungs));

@override
String toString() {
  return 'PostMedia(url: $url, altText: $altText, rungs: $rungs)';
}


}

/// @nodoc
abstract mixin class _$PostMediaCopyWith<$Res> implements $PostMediaCopyWith<$Res> {
  factory _$PostMediaCopyWith(_PostMedia value, $Res Function(_PostMedia) _then) = __$PostMediaCopyWithImpl;
@override @useResult
$Res call({
 String url, String altText, List<PictureRung> rungs
});




}
/// @nodoc
class __$PostMediaCopyWithImpl<$Res>
    implements _$PostMediaCopyWith<$Res> {
  __$PostMediaCopyWithImpl(this._self, this._then);

  final _PostMedia _self;
  final $Res Function(_PostMedia) _then;

/// Create a copy of PostMedia
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? url = null,Object? altText = null,Object? rungs = null,}) {
  return _then(_PostMedia(
url: null == url ? _self.url : url // ignore: cast_nullable_to_non_nullable
as String,altText: null == altText ? _self.altText : altText // ignore: cast_nullable_to_non_nullable
as String,rungs: null == rungs ? _self._rungs : rungs // ignore: cast_nullable_to_non_nullable
as List<PictureRung>,
  ));
}


}

/// @nodoc
mixin _$Post {

 String get id; PostDesigner get designer; String get caption; List<String> get styleTags; List<PostMedia> get media; int get likeCount; int get commentCount; DateTime get createdAt;/// The ISO 4217 currency of [basePriceCents]: the designer's own, as the
/// API stores it.
 String get currency;/// Base price in minor units of [currency]; `null` = "quote on request".
 int? get basePriceCents; int get turnaroundDays;/// Viewer-scoped engagement (web `viewPost` parity).
 bool get liked; bool get saved; int get repostCount; int get saveCount; int get shareCount; bool get reposted;/// The measurement-snapshot ref a C15 composer post carries when the
/// attach toggle is ON (M-11: posts carry the fit data this look was
/// tailored for) — the vault session's id at publish time. Seed
/// posts and snapshot-less publishes carry `null`.
 String? get snapshotSessionId;/// The post's 3D garment is ready, so Try On is offered on it (the API's
/// `try_on_ready`).
 bool get tryOnReady;/// The garment length in cm the seller gave (`garment_length_cm`).
 double? get garmentLengthCm;/// The 3D garment's reader saw the photo cut off the hem and no length is
/// given: the author is asked for it (`garment_length_wanted`).
 bool get garmentLengthWanted;/// Every picture shows only the back of the garment, so it has no 3D
/// garment or Try On: the author is asked for a photo of the front
/// (`front_photo_wanted`).
 bool get frontPhotoWanted;/// The models tagged in this look.
 List<ModelRef> get modelTags;/// A Reel or a live replay read through the post endpoints (its kind is
/// `reel` or `replay`): it opens in the Reels player, never Post Detail.
 bool get reel;
/// Create a copy of Post
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$PostCopyWith<Post> get copyWith => _$PostCopyWithImpl<Post>(this as Post, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is Post&&(identical(other.id, id) || other.id == id)&&(identical(other.designer, designer) || other.designer == designer)&&(identical(other.caption, caption) || other.caption == caption)&&const DeepCollectionEquality().equals(other.styleTags, styleTags)&&const DeepCollectionEquality().equals(other.media, media)&&(identical(other.likeCount, likeCount) || other.likeCount == likeCount)&&(identical(other.commentCount, commentCount) || other.commentCount == commentCount)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt)&&(identical(other.currency, currency) || other.currency == currency)&&(identical(other.basePriceCents, basePriceCents) || other.basePriceCents == basePriceCents)&&(identical(other.turnaroundDays, turnaroundDays) || other.turnaroundDays == turnaroundDays)&&(identical(other.liked, liked) || other.liked == liked)&&(identical(other.saved, saved) || other.saved == saved)&&(identical(other.repostCount, repostCount) || other.repostCount == repostCount)&&(identical(other.saveCount, saveCount) || other.saveCount == saveCount)&&(identical(other.shareCount, shareCount) || other.shareCount == shareCount)&&(identical(other.reposted, reposted) || other.reposted == reposted)&&(identical(other.snapshotSessionId, snapshotSessionId) || other.snapshotSessionId == snapshotSessionId)&&(identical(other.tryOnReady, tryOnReady) || other.tryOnReady == tryOnReady)&&(identical(other.garmentLengthCm, garmentLengthCm) || other.garmentLengthCm == garmentLengthCm)&&(identical(other.garmentLengthWanted, garmentLengthWanted) || other.garmentLengthWanted == garmentLengthWanted)&&(identical(other.frontPhotoWanted, frontPhotoWanted) || other.frontPhotoWanted == frontPhotoWanted)&&const DeepCollectionEquality().equals(other.modelTags, modelTags)&&(identical(other.reel, reel) || other.reel == reel));
}


@override
int get hashCode => Object.hashAll([runtimeType,id,designer,caption,const DeepCollectionEquality().hash(styleTags),const DeepCollectionEquality().hash(media),likeCount,commentCount,createdAt,currency,basePriceCents,turnaroundDays,liked,saved,repostCount,saveCount,shareCount,reposted,snapshotSessionId,tryOnReady,garmentLengthCm,garmentLengthWanted,frontPhotoWanted,const DeepCollectionEquality().hash(modelTags),reel]);

@override
String toString() {
  return 'Post(id: $id, designer: $designer, caption: $caption, styleTags: $styleTags, media: $media, likeCount: $likeCount, commentCount: $commentCount, createdAt: $createdAt, currency: $currency, basePriceCents: $basePriceCents, turnaroundDays: $turnaroundDays, liked: $liked, saved: $saved, repostCount: $repostCount, saveCount: $saveCount, shareCount: $shareCount, reposted: $reposted, snapshotSessionId: $snapshotSessionId, tryOnReady: $tryOnReady, garmentLengthCm: $garmentLengthCm, garmentLengthWanted: $garmentLengthWanted, frontPhotoWanted: $frontPhotoWanted, modelTags: $modelTags, reel: $reel)';
}


}

/// @nodoc
abstract mixin class $PostCopyWith<$Res>  {
  factory $PostCopyWith(Post value, $Res Function(Post) _then) = _$PostCopyWithImpl;
@useResult
$Res call({
 String id, PostDesigner designer, String caption, List<String> styleTags, List<PostMedia> media, int likeCount, int commentCount, DateTime createdAt, String currency, int? basePriceCents, int turnaroundDays, bool liked, bool saved, int repostCount, int saveCount, int shareCount, bool reposted, String? snapshotSessionId, bool tryOnReady, double? garmentLengthCm, bool garmentLengthWanted, bool frontPhotoWanted, List<ModelRef> modelTags, bool reel
});


$PostDesignerCopyWith<$Res> get designer;

}
/// @nodoc
class _$PostCopyWithImpl<$Res>
    implements $PostCopyWith<$Res> {
  _$PostCopyWithImpl(this._self, this._then);

  final Post _self;
  final $Res Function(Post) _then;

/// Create a copy of Post
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? designer = null,Object? caption = null,Object? styleTags = null,Object? media = null,Object? likeCount = null,Object? commentCount = null,Object? createdAt = null,Object? currency = null,Object? basePriceCents = freezed,Object? turnaroundDays = null,Object? liked = null,Object? saved = null,Object? repostCount = null,Object? saveCount = null,Object? shareCount = null,Object? reposted = null,Object? snapshotSessionId = freezed,Object? tryOnReady = null,Object? garmentLengthCm = freezed,Object? garmentLengthWanted = null,Object? frontPhotoWanted = null,Object? modelTags = null,Object? reel = null,}) {
  return _then(Post(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,designer: null == designer ? _self.designer : designer // ignore: cast_nullable_to_non_nullable
as PostDesigner,caption: null == caption ? _self.caption : caption // ignore: cast_nullable_to_non_nullable
as String,styleTags: null == styleTags ? _self.styleTags : styleTags // ignore: cast_nullable_to_non_nullable
as List<String>,media: null == media ? _self.media : media // ignore: cast_nullable_to_non_nullable
as List<PostMedia>,likeCount: null == likeCount ? _self.likeCount : likeCount // ignore: cast_nullable_to_non_nullable
as int,commentCount: null == commentCount ? _self.commentCount : commentCount // ignore: cast_nullable_to_non_nullable
as int,createdAt: null == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime,currency: null == currency ? _self.currency : currency // ignore: cast_nullable_to_non_nullable
as String,basePriceCents: freezed == basePriceCents ? _self.basePriceCents : basePriceCents // ignore: cast_nullable_to_non_nullable
as int?,turnaroundDays: null == turnaroundDays ? _self.turnaroundDays : turnaroundDays // ignore: cast_nullable_to_non_nullable
as int,liked: null == liked ? _self.liked : liked // ignore: cast_nullable_to_non_nullable
as bool,saved: null == saved ? _self.saved : saved // ignore: cast_nullable_to_non_nullable
as bool,repostCount: null == repostCount ? _self.repostCount : repostCount // ignore: cast_nullable_to_non_nullable
as int,saveCount: null == saveCount ? _self.saveCount : saveCount // ignore: cast_nullable_to_non_nullable
as int,shareCount: null == shareCount ? _self.shareCount : shareCount // ignore: cast_nullable_to_non_nullable
as int,reposted: null == reposted ? _self.reposted : reposted // ignore: cast_nullable_to_non_nullable
as bool,snapshotSessionId: freezed == snapshotSessionId ? _self.snapshotSessionId : snapshotSessionId // ignore: cast_nullable_to_non_nullable
as String?,tryOnReady: null == tryOnReady ? _self.tryOnReady : tryOnReady // ignore: cast_nullable_to_non_nullable
as bool,garmentLengthCm: freezed == garmentLengthCm ? _self.garmentLengthCm : garmentLengthCm // ignore: cast_nullable_to_non_nullable
as double?,garmentLengthWanted: null == garmentLengthWanted ? _self.garmentLengthWanted : garmentLengthWanted // ignore: cast_nullable_to_non_nullable
as bool,frontPhotoWanted: null == frontPhotoWanted ? _self.frontPhotoWanted : frontPhotoWanted // ignore: cast_nullable_to_non_nullable
as bool,modelTags: null == modelTags ? _self.modelTags : modelTags // ignore: cast_nullable_to_non_nullable
as List<ModelRef>,reel: null == reel ? _self.reel : reel // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of Post
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PostDesignerCopyWith<$Res> get designer {
  
  return $PostDesignerCopyWith<$Res>(_self.designer, (value) {
    return _then(_self.copyWith(designer: value));
  });
}
}


/// Adds pattern-matching-related methods to [Post].
extension PostPatterns on Post {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _Post value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _Post() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _Post value)  $default,){
final _that = this;
switch (_that) {
case _Post():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _Post value)?  $default,){
final _that = this;
switch (_that) {
case _Post() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  PostDesigner designer,  String caption,  List<String> styleTags,  List<PostMedia> media,  int likeCount,  int commentCount,  DateTime createdAt,  String currency,  int? basePriceCents,  int turnaroundDays,  bool liked,  bool saved,  int repostCount,  int saveCount,  int shareCount,  bool reposted,  String? snapshotSessionId,  bool tryOnReady,  double? garmentLengthCm,  bool garmentLengthWanted,  bool frontPhotoWanted,  List<ModelRef> modelTags,  bool reel)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _Post() when $default != null:
return $default(_that.id,_that.designer,_that.caption,_that.styleTags,_that.media,_that.likeCount,_that.commentCount,_that.createdAt,_that.currency,_that.basePriceCents,_that.turnaroundDays,_that.liked,_that.saved,_that.repostCount,_that.saveCount,_that.shareCount,_that.reposted,_that.snapshotSessionId,_that.tryOnReady,_that.garmentLengthCm,_that.garmentLengthWanted,_that.frontPhotoWanted,_that.modelTags,_that.reel);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  PostDesigner designer,  String caption,  List<String> styleTags,  List<PostMedia> media,  int likeCount,  int commentCount,  DateTime createdAt,  String currency,  int? basePriceCents,  int turnaroundDays,  bool liked,  bool saved,  int repostCount,  int saveCount,  int shareCount,  bool reposted,  String? snapshotSessionId,  bool tryOnReady,  double? garmentLengthCm,  bool garmentLengthWanted,  bool frontPhotoWanted,  List<ModelRef> modelTags,  bool reel)  $default,) {final _that = this;
switch (_that) {
case _Post():
return $default(_that.id,_that.designer,_that.caption,_that.styleTags,_that.media,_that.likeCount,_that.commentCount,_that.createdAt,_that.currency,_that.basePriceCents,_that.turnaroundDays,_that.liked,_that.saved,_that.repostCount,_that.saveCount,_that.shareCount,_that.reposted,_that.snapshotSessionId,_that.tryOnReady,_that.garmentLengthCm,_that.garmentLengthWanted,_that.frontPhotoWanted,_that.modelTags,_that.reel);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  PostDesigner designer,  String caption,  List<String> styleTags,  List<PostMedia> media,  int likeCount,  int commentCount,  DateTime createdAt,  String currency,  int? basePriceCents,  int turnaroundDays,  bool liked,  bool saved,  int repostCount,  int saveCount,  int shareCount,  bool reposted,  String? snapshotSessionId,  bool tryOnReady,  double? garmentLengthCm,  bool garmentLengthWanted,  bool frontPhotoWanted,  List<ModelRef> modelTags,  bool reel)?  $default,) {final _that = this;
switch (_that) {
case _Post() when $default != null:
return $default(_that.id,_that.designer,_that.caption,_that.styleTags,_that.media,_that.likeCount,_that.commentCount,_that.createdAt,_that.currency,_that.basePriceCents,_that.turnaroundDays,_that.liked,_that.saved,_that.repostCount,_that.saveCount,_that.shareCount,_that.reposted,_that.snapshotSessionId,_that.tryOnReady,_that.garmentLengthCm,_that.garmentLengthWanted,_that.frontPhotoWanted,_that.modelTags,_that.reel);case _:
  return null;

}
}

}

/// @nodoc


class _Post implements Post {
  const _Post({required this.id, required this.designer, required this.caption, required  List<String> styleTags, required  List<PostMedia> media, required this.likeCount, required this.commentCount, required this.createdAt, required this.currency, this.basePriceCents, this.turnaroundDays = 0, this.liked = false, this.saved = false, this.repostCount = 0, this.saveCount = 0, this.shareCount = 0, this.reposted = false, this.snapshotSessionId, this.tryOnReady = false, this.garmentLengthCm, this.garmentLengthWanted = false, this.frontPhotoWanted = false,  List<ModelRef> modelTags = const <ModelRef>[], this.reel = false}): _styleTags = styleTags,_media = media,_modelTags = modelTags;
  

@override final  String id;
@override final  PostDesigner designer;
@override final  String caption;
 final  List<String> _styleTags;
@override List<String> get styleTags {
  if (_styleTags is EqualUnmodifiableListView) return _styleTags;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_styleTags);
}

 final  List<PostMedia> _media;
@override List<PostMedia> get media {
  if (_media is EqualUnmodifiableListView) return _media;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_media);
}

@override final  int likeCount;
@override final  int commentCount;
@override final  DateTime createdAt;
/// The ISO 4217 currency of [basePriceCents]: the designer's own, as the
/// API stores it.
@override final  String currency;
/// Base price in minor units of [currency]; `null` = "quote on request".
@override final  int? basePriceCents;
@override@JsonKey() final  int turnaroundDays;
/// Viewer-scoped engagement (web `viewPost` parity).
@override@JsonKey() final  bool liked;
@override@JsonKey() final  bool saved;
@override@JsonKey() final  int repostCount;
@override@JsonKey() final  int saveCount;
@override@JsonKey() final  int shareCount;
@override@JsonKey() final  bool reposted;
/// The measurement-snapshot ref a C15 composer post carries when the
/// attach toggle is ON (M-11: posts carry the fit data this look was
/// tailored for) — the vault session's id at publish time. Seed
/// posts and snapshot-less publishes carry `null`.
@override final  String? snapshotSessionId;
/// The post's 3D garment is ready, so Try On is offered on it (the API's
/// `try_on_ready`).
@override@JsonKey() final  bool tryOnReady;
/// The garment length in cm the seller gave (`garment_length_cm`).
@override final  double? garmentLengthCm;
/// The 3D garment's reader saw the photo cut off the hem and no length is
/// given: the author is asked for it (`garment_length_wanted`).
@override@JsonKey() final  bool garmentLengthWanted;
/// Every picture shows only the back of the garment, so it has no 3D
/// garment or Try On: the author is asked for a photo of the front
/// (`front_photo_wanted`).
@override@JsonKey() final  bool frontPhotoWanted;
/// The models tagged in this look.
 final  List<ModelRef> _modelTags;
/// The models tagged in this look.
@override@JsonKey() List<ModelRef> get modelTags {
  if (_modelTags is EqualUnmodifiableListView) return _modelTags;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_modelTags);
}

/// A Reel or a live replay read through the post endpoints (its kind is
/// `reel` or `replay`): it opens in the Reels player, never Post Detail.
@override@JsonKey() final  bool reel;

/// Create a copy of Post
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$PostCopyWith<_Post> get copyWith => __$PostCopyWithImpl<_Post>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _Post&&(identical(other.id, id) || other.id == id)&&(identical(other.designer, designer) || other.designer == designer)&&(identical(other.caption, caption) || other.caption == caption)&&const DeepCollectionEquality().equals(other._styleTags, _styleTags)&&const DeepCollectionEquality().equals(other._media, _media)&&(identical(other.likeCount, likeCount) || other.likeCount == likeCount)&&(identical(other.commentCount, commentCount) || other.commentCount == commentCount)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt)&&(identical(other.currency, currency) || other.currency == currency)&&(identical(other.basePriceCents, basePriceCents) || other.basePriceCents == basePriceCents)&&(identical(other.turnaroundDays, turnaroundDays) || other.turnaroundDays == turnaroundDays)&&(identical(other.liked, liked) || other.liked == liked)&&(identical(other.saved, saved) || other.saved == saved)&&(identical(other.repostCount, repostCount) || other.repostCount == repostCount)&&(identical(other.saveCount, saveCount) || other.saveCount == saveCount)&&(identical(other.shareCount, shareCount) || other.shareCount == shareCount)&&(identical(other.reposted, reposted) || other.reposted == reposted)&&(identical(other.snapshotSessionId, snapshotSessionId) || other.snapshotSessionId == snapshotSessionId)&&(identical(other.tryOnReady, tryOnReady) || other.tryOnReady == tryOnReady)&&(identical(other.garmentLengthCm, garmentLengthCm) || other.garmentLengthCm == garmentLengthCm)&&(identical(other.garmentLengthWanted, garmentLengthWanted) || other.garmentLengthWanted == garmentLengthWanted)&&(identical(other.frontPhotoWanted, frontPhotoWanted) || other.frontPhotoWanted == frontPhotoWanted)&&const DeepCollectionEquality().equals(other._modelTags, _modelTags)&&(identical(other.reel, reel) || other.reel == reel));
}


@override
int get hashCode => Object.hashAll([runtimeType,id,designer,caption,const DeepCollectionEquality().hash(_styleTags),const DeepCollectionEquality().hash(_media),likeCount,commentCount,createdAt,currency,basePriceCents,turnaroundDays,liked,saved,repostCount,saveCount,shareCount,reposted,snapshotSessionId,tryOnReady,garmentLengthCm,garmentLengthWanted,frontPhotoWanted,const DeepCollectionEquality().hash(_modelTags),reel]);

@override
String toString() {
  return 'Post(id: $id, designer: $designer, caption: $caption, styleTags: $styleTags, media: $media, likeCount: $likeCount, commentCount: $commentCount, createdAt: $createdAt, currency: $currency, basePriceCents: $basePriceCents, turnaroundDays: $turnaroundDays, liked: $liked, saved: $saved, repostCount: $repostCount, saveCount: $saveCount, shareCount: $shareCount, reposted: $reposted, snapshotSessionId: $snapshotSessionId, tryOnReady: $tryOnReady, garmentLengthCm: $garmentLengthCm, garmentLengthWanted: $garmentLengthWanted, frontPhotoWanted: $frontPhotoWanted, modelTags: $modelTags, reel: $reel)';
}


}

/// @nodoc
abstract mixin class _$PostCopyWith<$Res> implements $PostCopyWith<$Res> {
  factory _$PostCopyWith(_Post value, $Res Function(_Post) _then) = __$PostCopyWithImpl;
@override @useResult
$Res call({
 String id, PostDesigner designer, String caption, List<String> styleTags, List<PostMedia> media, int likeCount, int commentCount, DateTime createdAt, String currency, int? basePriceCents, int turnaroundDays, bool liked, bool saved, int repostCount, int saveCount, int shareCount, bool reposted, String? snapshotSessionId, bool tryOnReady, double? garmentLengthCm, bool garmentLengthWanted, bool frontPhotoWanted, List<ModelRef> modelTags, bool reel
});


@override $PostDesignerCopyWith<$Res> get designer;

}
/// @nodoc
class __$PostCopyWithImpl<$Res>
    implements _$PostCopyWith<$Res> {
  __$PostCopyWithImpl(this._self, this._then);

  final _Post _self;
  final $Res Function(_Post) _then;

/// Create a copy of Post
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? designer = null,Object? caption = null,Object? styleTags = null,Object? media = null,Object? likeCount = null,Object? commentCount = null,Object? createdAt = null,Object? currency = null,Object? basePriceCents = freezed,Object? turnaroundDays = null,Object? liked = null,Object? saved = null,Object? repostCount = null,Object? saveCount = null,Object? shareCount = null,Object? reposted = null,Object? snapshotSessionId = freezed,Object? tryOnReady = null,Object? garmentLengthCm = freezed,Object? garmentLengthWanted = null,Object? frontPhotoWanted = null,Object? modelTags = null,Object? reel = null,}) {
  return _then(_Post(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,designer: null == designer ? _self.designer : designer // ignore: cast_nullable_to_non_nullable
as PostDesigner,caption: null == caption ? _self.caption : caption // ignore: cast_nullable_to_non_nullable
as String,styleTags: null == styleTags ? _self._styleTags : styleTags // ignore: cast_nullable_to_non_nullable
as List<String>,media: null == media ? _self._media : media // ignore: cast_nullable_to_non_nullable
as List<PostMedia>,likeCount: null == likeCount ? _self.likeCount : likeCount // ignore: cast_nullable_to_non_nullable
as int,commentCount: null == commentCount ? _self.commentCount : commentCount // ignore: cast_nullable_to_non_nullable
as int,createdAt: null == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime,currency: null == currency ? _self.currency : currency // ignore: cast_nullable_to_non_nullable
as String,basePriceCents: freezed == basePriceCents ? _self.basePriceCents : basePriceCents // ignore: cast_nullable_to_non_nullable
as int?,turnaroundDays: null == turnaroundDays ? _self.turnaroundDays : turnaroundDays // ignore: cast_nullable_to_non_nullable
as int,liked: null == liked ? _self.liked : liked // ignore: cast_nullable_to_non_nullable
as bool,saved: null == saved ? _self.saved : saved // ignore: cast_nullable_to_non_nullable
as bool,repostCount: null == repostCount ? _self.repostCount : repostCount // ignore: cast_nullable_to_non_nullable
as int,saveCount: null == saveCount ? _self.saveCount : saveCount // ignore: cast_nullable_to_non_nullable
as int,shareCount: null == shareCount ? _self.shareCount : shareCount // ignore: cast_nullable_to_non_nullable
as int,reposted: null == reposted ? _self.reposted : reposted // ignore: cast_nullable_to_non_nullable
as bool,snapshotSessionId: freezed == snapshotSessionId ? _self.snapshotSessionId : snapshotSessionId // ignore: cast_nullable_to_non_nullable
as String?,tryOnReady: null == tryOnReady ? _self.tryOnReady : tryOnReady // ignore: cast_nullable_to_non_nullable
as bool,garmentLengthCm: freezed == garmentLengthCm ? _self.garmentLengthCm : garmentLengthCm // ignore: cast_nullable_to_non_nullable
as double?,garmentLengthWanted: null == garmentLengthWanted ? _self.garmentLengthWanted : garmentLengthWanted // ignore: cast_nullable_to_non_nullable
as bool,frontPhotoWanted: null == frontPhotoWanted ? _self.frontPhotoWanted : frontPhotoWanted // ignore: cast_nullable_to_non_nullable
as bool,modelTags: null == modelTags ? _self._modelTags : modelTags // ignore: cast_nullable_to_non_nullable
as List<ModelRef>,reel: null == reel ? _self.reel : reel // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of Post
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$PostDesignerCopyWith<$Res> get designer {
  
  return $PostDesignerCopyWith<$Res>(_self.designer, (value) {
    return _then(_self.copyWith(designer: value));
  });
}
}

// dart format on
