// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'profile_view_model.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$OwnProfileState {

 Profile get profile; int get followersCount; int get followingCount; bool get designerEnabled; List<Post> get looks;
/// Create a copy of OwnProfileState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$OwnProfileStateCopyWith<OwnProfileState> get copyWith => _$OwnProfileStateCopyWithImpl<OwnProfileState>(this as OwnProfileState, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OwnProfileState&&(identical(other.profile, profile) || other.profile == profile)&&(identical(other.followersCount, followersCount) || other.followersCount == followersCount)&&(identical(other.followingCount, followingCount) || other.followingCount == followingCount)&&(identical(other.designerEnabled, designerEnabled) || other.designerEnabled == designerEnabled)&&const DeepCollectionEquality().equals(other.looks, looks));
}


@override
int get hashCode => Object.hash(runtimeType,profile,followersCount,followingCount,designerEnabled,const DeepCollectionEquality().hash(looks));

@override
String toString() {
  return 'OwnProfileState(profile: $profile, followersCount: $followersCount, followingCount: $followingCount, designerEnabled: $designerEnabled, looks: $looks)';
}


}

/// @nodoc
abstract mixin class $OwnProfileStateCopyWith<$Res>  {
  factory $OwnProfileStateCopyWith(OwnProfileState value, $Res Function(OwnProfileState) _then) = _$OwnProfileStateCopyWithImpl;
@useResult
$Res call({
 Profile profile, int followersCount, int followingCount, bool designerEnabled, List<Post> looks
});


$ProfileCopyWith<$Res> get profile;

}
/// @nodoc
class _$OwnProfileStateCopyWithImpl<$Res>
    implements $OwnProfileStateCopyWith<$Res> {
  _$OwnProfileStateCopyWithImpl(this._self, this._then);

  final OwnProfileState _self;
  final $Res Function(OwnProfileState) _then;

/// Create a copy of OwnProfileState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? profile = null,Object? followersCount = null,Object? followingCount = null,Object? designerEnabled = null,Object? looks = null,}) {
  return _then(OwnProfileState(
profile: null == profile ? _self.profile : profile // ignore: cast_nullable_to_non_nullable
as Profile,followersCount: null == followersCount ? _self.followersCount : followersCount // ignore: cast_nullable_to_non_nullable
as int,followingCount: null == followingCount ? _self.followingCount : followingCount // ignore: cast_nullable_to_non_nullable
as int,designerEnabled: null == designerEnabled ? _self.designerEnabled : designerEnabled // ignore: cast_nullable_to_non_nullable
as bool,looks: null == looks ? _self.looks : looks // ignore: cast_nullable_to_non_nullable
as List<Post>,
  ));
}
/// Create a copy of OwnProfileState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ProfileCopyWith<$Res> get profile {
  
  return $ProfileCopyWith<$Res>(_self.profile, (value) {
    return _then(_self.copyWith(profile: value));
  });
}
}


/// Adds pattern-matching-related methods to [OwnProfileState].
extension OwnProfileStatePatterns on OwnProfileState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _OwnProfileState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _OwnProfileState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _OwnProfileState value)  $default,){
final _that = this;
switch (_that) {
case _OwnProfileState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _OwnProfileState value)?  $default,){
final _that = this;
switch (_that) {
case _OwnProfileState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( Profile profile,  int followersCount,  int followingCount,  bool designerEnabled,  List<Post> looks)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _OwnProfileState() when $default != null:
return $default(_that.profile,_that.followersCount,_that.followingCount,_that.designerEnabled,_that.looks);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( Profile profile,  int followersCount,  int followingCount,  bool designerEnabled,  List<Post> looks)  $default,) {final _that = this;
switch (_that) {
case _OwnProfileState():
return $default(_that.profile,_that.followersCount,_that.followingCount,_that.designerEnabled,_that.looks);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( Profile profile,  int followersCount,  int followingCount,  bool designerEnabled,  List<Post> looks)?  $default,) {final _that = this;
switch (_that) {
case _OwnProfileState() when $default != null:
return $default(_that.profile,_that.followersCount,_that.followingCount,_that.designerEnabled,_that.looks);case _:
  return null;

}
}

}

/// @nodoc


class _OwnProfileState implements OwnProfileState {
  const _OwnProfileState({required this.profile, this.followersCount = 0, this.followingCount = 0, this.designerEnabled = false,  List<Post> looks = const <Post>[]}): _looks = looks;
  

@override final  Profile profile;
@override@JsonKey() final  int followersCount;
@override@JsonKey() final  int followingCount;
@override@JsonKey() final  bool designerEnabled;
 final  List<Post> _looks;
@override@JsonKey() List<Post> get looks {
  if (_looks is EqualUnmodifiableListView) return _looks;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_looks);
}


/// Create a copy of OwnProfileState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$OwnProfileStateCopyWith<_OwnProfileState> get copyWith => __$OwnProfileStateCopyWithImpl<_OwnProfileState>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _OwnProfileState&&(identical(other.profile, profile) || other.profile == profile)&&(identical(other.followersCount, followersCount) || other.followersCount == followersCount)&&(identical(other.followingCount, followingCount) || other.followingCount == followingCount)&&(identical(other.designerEnabled, designerEnabled) || other.designerEnabled == designerEnabled)&&const DeepCollectionEquality().equals(other._looks, _looks));
}


@override
int get hashCode => Object.hash(runtimeType,profile,followersCount,followingCount,designerEnabled,const DeepCollectionEquality().hash(_looks));

@override
String toString() {
  return 'OwnProfileState(profile: $profile, followersCount: $followersCount, followingCount: $followingCount, designerEnabled: $designerEnabled, looks: $looks)';
}


}

/// @nodoc
abstract mixin class _$OwnProfileStateCopyWith<$Res> implements $OwnProfileStateCopyWith<$Res> {
  factory _$OwnProfileStateCopyWith(_OwnProfileState value, $Res Function(_OwnProfileState) _then) = __$OwnProfileStateCopyWithImpl;
@override @useResult
$Res call({
 Profile profile, int followersCount, int followingCount, bool designerEnabled, List<Post> looks
});


@override $ProfileCopyWith<$Res> get profile;

}
/// @nodoc
class __$OwnProfileStateCopyWithImpl<$Res>
    implements _$OwnProfileStateCopyWith<$Res> {
  __$OwnProfileStateCopyWithImpl(this._self, this._then);

  final _OwnProfileState _self;
  final $Res Function(_OwnProfileState) _then;

/// Create a copy of OwnProfileState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? profile = null,Object? followersCount = null,Object? followingCount = null,Object? designerEnabled = null,Object? looks = null,}) {
  return _then(_OwnProfileState(
profile: null == profile ? _self.profile : profile // ignore: cast_nullable_to_non_nullable
as Profile,followersCount: null == followersCount ? _self.followersCount : followersCount // ignore: cast_nullable_to_non_nullable
as int,followingCount: null == followingCount ? _self.followingCount : followingCount // ignore: cast_nullable_to_non_nullable
as int,designerEnabled: null == designerEnabled ? _self.designerEnabled : designerEnabled // ignore: cast_nullable_to_non_nullable
as bool,looks: null == looks ? _self._looks : looks // ignore: cast_nullable_to_non_nullable
as List<Post>,
  ));
}

/// Create a copy of OwnProfileState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ProfileCopyWith<$Res> get profile {
  
  return $ProfileCopyWith<$Res>(_self.profile, (value) {
    return _then(_self.copyWith(profile: value));
  });
}
}

// dart format on
