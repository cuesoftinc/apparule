// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'thread_message.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ThreadMessage {

 String get id; String get orderId; String get authorId; String get body; DateTime get createdAt;/// Whether the signed-in viewer authored it (drives bubble side).
 bool get own;/// The message's photos, in order (a device or bundled path while it is
/// sending, the signed media URL once the API has it).
 List<String> get imageUrls;
/// Create a copy of ThreadMessage
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ThreadMessageCopyWith<ThreadMessage> get copyWith => _$ThreadMessageCopyWithImpl<ThreadMessage>(this as ThreadMessage, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ThreadMessage&&(identical(other.id, id) || other.id == id)&&(identical(other.orderId, orderId) || other.orderId == orderId)&&(identical(other.authorId, authorId) || other.authorId == authorId)&&(identical(other.body, body) || other.body == body)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt)&&(identical(other.own, own) || other.own == own)&&const DeepCollectionEquality().equals(other.imageUrls, imageUrls));
}


@override
int get hashCode => Object.hash(runtimeType,id,orderId,authorId,body,createdAt,own,const DeepCollectionEquality().hash(imageUrls));

@override
String toString() {
  return 'ThreadMessage(id: $id, orderId: $orderId, authorId: $authorId, body: $body, createdAt: $createdAt, own: $own, imageUrls: $imageUrls)';
}


}

/// @nodoc
abstract mixin class $ThreadMessageCopyWith<$Res>  {
  factory $ThreadMessageCopyWith(ThreadMessage value, $Res Function(ThreadMessage) _then) = _$ThreadMessageCopyWithImpl;
@useResult
$Res call({
 String id, String orderId, String authorId, String body, DateTime createdAt, bool own, List<String> imageUrls
});




}
/// @nodoc
class _$ThreadMessageCopyWithImpl<$Res>
    implements $ThreadMessageCopyWith<$Res> {
  _$ThreadMessageCopyWithImpl(this._self, this._then);

  final ThreadMessage _self;
  final $Res Function(ThreadMessage) _then;

/// Create a copy of ThreadMessage
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? orderId = null,Object? authorId = null,Object? body = null,Object? createdAt = null,Object? own = null,Object? imageUrls = null,}) {
  return _then(ThreadMessage(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,orderId: null == orderId ? _self.orderId : orderId // ignore: cast_nullable_to_non_nullable
as String,authorId: null == authorId ? _self.authorId : authorId // ignore: cast_nullable_to_non_nullable
as String,body: null == body ? _self.body : body // ignore: cast_nullable_to_non_nullable
as String,createdAt: null == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime,own: null == own ? _self.own : own // ignore: cast_nullable_to_non_nullable
as bool,imageUrls: null == imageUrls ? _self.imageUrls : imageUrls // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}

}


/// Adds pattern-matching-related methods to [ThreadMessage].
extension ThreadMessagePatterns on ThreadMessage {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ThreadMessage value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ThreadMessage() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ThreadMessage value)  $default,){
final _that = this;
switch (_that) {
case _ThreadMessage():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ThreadMessage value)?  $default,){
final _that = this;
switch (_that) {
case _ThreadMessage() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String orderId,  String authorId,  String body,  DateTime createdAt,  bool own,  List<String> imageUrls)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ThreadMessage() when $default != null:
return $default(_that.id,_that.orderId,_that.authorId,_that.body,_that.createdAt,_that.own,_that.imageUrls);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String orderId,  String authorId,  String body,  DateTime createdAt,  bool own,  List<String> imageUrls)  $default,) {final _that = this;
switch (_that) {
case _ThreadMessage():
return $default(_that.id,_that.orderId,_that.authorId,_that.body,_that.createdAt,_that.own,_that.imageUrls);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String orderId,  String authorId,  String body,  DateTime createdAt,  bool own,  List<String> imageUrls)?  $default,) {final _that = this;
switch (_that) {
case _ThreadMessage() when $default != null:
return $default(_that.id,_that.orderId,_that.authorId,_that.body,_that.createdAt,_that.own,_that.imageUrls);case _:
  return null;

}
}

}

/// @nodoc


class _ThreadMessage implements ThreadMessage {
  const _ThreadMessage({required this.id, required this.orderId, required this.authorId, required this.body, required this.createdAt, required this.own,  List<String> imageUrls = const <String>[]}): _imageUrls = imageUrls;
  

@override final  String id;
@override final  String orderId;
@override final  String authorId;
@override final  String body;
@override final  DateTime createdAt;
/// Whether the signed-in viewer authored it (drives bubble side).
@override final  bool own;
/// The message's photos, in order (a device or bundled path while it is
/// sending, the signed media URL once the API has it).
 final  List<String> _imageUrls;
/// The message's photos, in order (a device or bundled path while it is
/// sending, the signed media URL once the API has it).
@override@JsonKey() List<String> get imageUrls {
  if (_imageUrls is EqualUnmodifiableListView) return _imageUrls;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_imageUrls);
}


/// Create a copy of ThreadMessage
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ThreadMessageCopyWith<_ThreadMessage> get copyWith => __$ThreadMessageCopyWithImpl<_ThreadMessage>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _ThreadMessage&&(identical(other.id, id) || other.id == id)&&(identical(other.orderId, orderId) || other.orderId == orderId)&&(identical(other.authorId, authorId) || other.authorId == authorId)&&(identical(other.body, body) || other.body == body)&&(identical(other.createdAt, createdAt) || other.createdAt == createdAt)&&(identical(other.own, own) || other.own == own)&&const DeepCollectionEquality().equals(other._imageUrls, _imageUrls));
}


@override
int get hashCode => Object.hash(runtimeType,id,orderId,authorId,body,createdAt,own,const DeepCollectionEquality().hash(_imageUrls));

@override
String toString() {
  return 'ThreadMessage(id: $id, orderId: $orderId, authorId: $authorId, body: $body, createdAt: $createdAt, own: $own, imageUrls: $imageUrls)';
}


}

/// @nodoc
abstract mixin class _$ThreadMessageCopyWith<$Res> implements $ThreadMessageCopyWith<$Res> {
  factory _$ThreadMessageCopyWith(_ThreadMessage value, $Res Function(_ThreadMessage) _then) = __$ThreadMessageCopyWithImpl;
@override @useResult
$Res call({
 String id, String orderId, String authorId, String body, DateTime createdAt, bool own, List<String> imageUrls
});




}
/// @nodoc
class __$ThreadMessageCopyWithImpl<$Res>
    implements _$ThreadMessageCopyWith<$Res> {
  __$ThreadMessageCopyWithImpl(this._self, this._then);

  final _ThreadMessage _self;
  final $Res Function(_ThreadMessage) _then;

/// Create a copy of ThreadMessage
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? orderId = null,Object? authorId = null,Object? body = null,Object? createdAt = null,Object? own = null,Object? imageUrls = null,}) {
  return _then(_ThreadMessage(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,orderId: null == orderId ? _self.orderId : orderId // ignore: cast_nullable_to_non_nullable
as String,authorId: null == authorId ? _self.authorId : authorId // ignore: cast_nullable_to_non_nullable
as String,body: null == body ? _self.body : body // ignore: cast_nullable_to_non_nullable
as String,createdAt: null == createdAt ? _self.createdAt : createdAt // ignore: cast_nullable_to_non_nullable
as DateTime,own: null == own ? _self.own : own // ignore: cast_nullable_to_non_nullable
as bool,imageUrls: null == imageUrls ? _self._imageUrls : imageUrls // ignore: cast_nullable_to_non_nullable
as List<String>,
  ));
}


}

// dart format on
