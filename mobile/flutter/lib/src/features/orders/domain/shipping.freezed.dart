// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'shipping.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$ShippingAddress {

 String get name; String get phone; String get line1; String get city; String get state; String get postalCode; String get country; String? get line2; String? get email; String? get company; String? get taxId;
/// Create a copy of ShippingAddress
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ShippingAddressCopyWith<ShippingAddress> get copyWith => _$ShippingAddressCopyWithImpl<ShippingAddress>(this as ShippingAddress, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ShippingAddress&&(identical(other.name, name) || other.name == name)&&(identical(other.phone, phone) || other.phone == phone)&&(identical(other.line1, line1) || other.line1 == line1)&&(identical(other.city, city) || other.city == city)&&(identical(other.state, state) || other.state == state)&&(identical(other.postalCode, postalCode) || other.postalCode == postalCode)&&(identical(other.country, country) || other.country == country)&&(identical(other.line2, line2) || other.line2 == line2)&&(identical(other.email, email) || other.email == email)&&(identical(other.company, company) || other.company == company)&&(identical(other.taxId, taxId) || other.taxId == taxId));
}


@override
int get hashCode => Object.hash(runtimeType,name,phone,line1,city,state,postalCode,country,line2,email,company,taxId);

@override
String toString() {
  return 'ShippingAddress(name: $name, phone: $phone, line1: $line1, city: $city, state: $state, postalCode: $postalCode, country: $country, line2: $line2, email: $email, company: $company, taxId: $taxId)';
}


}

/// @nodoc
abstract mixin class $ShippingAddressCopyWith<$Res>  {
  factory $ShippingAddressCopyWith(ShippingAddress value, $Res Function(ShippingAddress) _then) = _$ShippingAddressCopyWithImpl;
@useResult
$Res call({
 String name, String phone, String line1, String city, String state, String postalCode, String country, String? line2, String? email, String? company, String? taxId
});




}
/// @nodoc
class _$ShippingAddressCopyWithImpl<$Res>
    implements $ShippingAddressCopyWith<$Res> {
  _$ShippingAddressCopyWithImpl(this._self, this._then);

  final ShippingAddress _self;
  final $Res Function(ShippingAddress) _then;

/// Create a copy of ShippingAddress
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? name = null,Object? phone = null,Object? line1 = null,Object? city = null,Object? state = null,Object? postalCode = null,Object? country = null,Object? line2 = freezed,Object? email = freezed,Object? company = freezed,Object? taxId = freezed,}) {
  return _then(ShippingAddress(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,phone: null == phone ? _self.phone : phone // ignore: cast_nullable_to_non_nullable
as String,line1: null == line1 ? _self.line1 : line1 // ignore: cast_nullable_to_non_nullable
as String,city: null == city ? _self.city : city // ignore: cast_nullable_to_non_nullable
as String,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as String,postalCode: null == postalCode ? _self.postalCode : postalCode // ignore: cast_nullable_to_non_nullable
as String,country: null == country ? _self.country : country // ignore: cast_nullable_to_non_nullable
as String,line2: freezed == line2 ? _self.line2 : line2 // ignore: cast_nullable_to_non_nullable
as String?,email: freezed == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String?,company: freezed == company ? _self.company : company // ignore: cast_nullable_to_non_nullable
as String?,taxId: freezed == taxId ? _self.taxId : taxId // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [ShippingAddress].
extension ShippingAddressPatterns on ShippingAddress {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ShippingAddress value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ShippingAddress() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ShippingAddress value)  $default,){
final _that = this;
switch (_that) {
case _ShippingAddress():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ShippingAddress value)?  $default,){
final _that = this;
switch (_that) {
case _ShippingAddress() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String name,  String phone,  String line1,  String city,  String state,  String postalCode,  String country,  String? line2,  String? email,  String? company,  String? taxId)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ShippingAddress() when $default != null:
return $default(_that.name,_that.phone,_that.line1,_that.city,_that.state,_that.postalCode,_that.country,_that.line2,_that.email,_that.company,_that.taxId);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String name,  String phone,  String line1,  String city,  String state,  String postalCode,  String country,  String? line2,  String? email,  String? company,  String? taxId)  $default,) {final _that = this;
switch (_that) {
case _ShippingAddress():
return $default(_that.name,_that.phone,_that.line1,_that.city,_that.state,_that.postalCode,_that.country,_that.line2,_that.email,_that.company,_that.taxId);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String name,  String phone,  String line1,  String city,  String state,  String postalCode,  String country,  String? line2,  String? email,  String? company,  String? taxId)?  $default,) {final _that = this;
switch (_that) {
case _ShippingAddress() when $default != null:
return $default(_that.name,_that.phone,_that.line1,_that.city,_that.state,_that.postalCode,_that.country,_that.line2,_that.email,_that.company,_that.taxId);case _:
  return null;

}
}

}

/// @nodoc


class _ShippingAddress implements ShippingAddress {
  const _ShippingAddress({required this.name, required this.phone, required this.line1, required this.city, required this.state, required this.postalCode, required this.country, this.line2, this.email, this.company, this.taxId});
  

@override final  String name;
@override final  String phone;
@override final  String line1;
@override final  String city;
@override final  String state;
@override final  String postalCode;
@override final  String country;
@override final  String? line2;
@override final  String? email;
@override final  String? company;
@override final  String? taxId;

/// Create a copy of ShippingAddress
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ShippingAddressCopyWith<_ShippingAddress> get copyWith => __$ShippingAddressCopyWithImpl<_ShippingAddress>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _ShippingAddress&&(identical(other.name, name) || other.name == name)&&(identical(other.phone, phone) || other.phone == phone)&&(identical(other.line1, line1) || other.line1 == line1)&&(identical(other.city, city) || other.city == city)&&(identical(other.state, state) || other.state == state)&&(identical(other.postalCode, postalCode) || other.postalCode == postalCode)&&(identical(other.country, country) || other.country == country)&&(identical(other.line2, line2) || other.line2 == line2)&&(identical(other.email, email) || other.email == email)&&(identical(other.company, company) || other.company == company)&&(identical(other.taxId, taxId) || other.taxId == taxId));
}


@override
int get hashCode => Object.hash(runtimeType,name,phone,line1,city,state,postalCode,country,line2,email,company,taxId);

@override
String toString() {
  return 'ShippingAddress(name: $name, phone: $phone, line1: $line1, city: $city, state: $state, postalCode: $postalCode, country: $country, line2: $line2, email: $email, company: $company, taxId: $taxId)';
}


}

/// @nodoc
abstract mixin class _$ShippingAddressCopyWith<$Res> implements $ShippingAddressCopyWith<$Res> {
  factory _$ShippingAddressCopyWith(_ShippingAddress value, $Res Function(_ShippingAddress) _then) = __$ShippingAddressCopyWithImpl;
@override @useResult
$Res call({
 String name, String phone, String line1, String city, String state, String postalCode, String country, String? line2, String? email, String? company, String? taxId
});




}
/// @nodoc
class __$ShippingAddressCopyWithImpl<$Res>
    implements _$ShippingAddressCopyWith<$Res> {
  __$ShippingAddressCopyWithImpl(this._self, this._then);

  final _ShippingAddress _self;
  final $Res Function(_ShippingAddress) _then;

/// Create a copy of ShippingAddress
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? name = null,Object? phone = null,Object? line1 = null,Object? city = null,Object? state = null,Object? postalCode = null,Object? country = null,Object? line2 = freezed,Object? email = freezed,Object? company = freezed,Object? taxId = freezed,}) {
  return _then(_ShippingAddress(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,phone: null == phone ? _self.phone : phone // ignore: cast_nullable_to_non_nullable
as String,line1: null == line1 ? _self.line1 : line1 // ignore: cast_nullable_to_non_nullable
as String,city: null == city ? _self.city : city // ignore: cast_nullable_to_non_nullable
as String,state: null == state ? _self.state : state // ignore: cast_nullable_to_non_nullable
as String,postalCode: null == postalCode ? _self.postalCode : postalCode // ignore: cast_nullable_to_non_nullable
as String,country: null == country ? _self.country : country // ignore: cast_nullable_to_non_nullable
as String,line2: freezed == line2 ? _self.line2 : line2 // ignore: cast_nullable_to_non_nullable
as String?,email: freezed == email ? _self.email : email // ignore: cast_nullable_to_non_nullable
as String?,company: freezed == company ? _self.company : company // ignore: cast_nullable_to_non_nullable
as String?,taxId: freezed == taxId ? _self.taxId : taxId // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

/// @nodoc
mixin _$ShippingParcel {

 String get garmentType; int get weightG; int get lengthCm; int get widthCm; int get heightCm;
/// Create a copy of ShippingParcel
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ShippingParcelCopyWith<ShippingParcel> get copyWith => _$ShippingParcelCopyWithImpl<ShippingParcel>(this as ShippingParcel, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ShippingParcel&&(identical(other.garmentType, garmentType) || other.garmentType == garmentType)&&(identical(other.weightG, weightG) || other.weightG == weightG)&&(identical(other.lengthCm, lengthCm) || other.lengthCm == lengthCm)&&(identical(other.widthCm, widthCm) || other.widthCm == widthCm)&&(identical(other.heightCm, heightCm) || other.heightCm == heightCm));
}


@override
int get hashCode => Object.hash(runtimeType,garmentType,weightG,lengthCm,widthCm,heightCm);

@override
String toString() {
  return 'ShippingParcel(garmentType: $garmentType, weightG: $weightG, lengthCm: $lengthCm, widthCm: $widthCm, heightCm: $heightCm)';
}


}

/// @nodoc
abstract mixin class $ShippingParcelCopyWith<$Res>  {
  factory $ShippingParcelCopyWith(ShippingParcel value, $Res Function(ShippingParcel) _then) = _$ShippingParcelCopyWithImpl;
@useResult
$Res call({
 String garmentType, int weightG, int lengthCm, int widthCm, int heightCm
});




}
/// @nodoc
class _$ShippingParcelCopyWithImpl<$Res>
    implements $ShippingParcelCopyWith<$Res> {
  _$ShippingParcelCopyWithImpl(this._self, this._then);

  final ShippingParcel _self;
  final $Res Function(ShippingParcel) _then;

/// Create a copy of ShippingParcel
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? garmentType = null,Object? weightG = null,Object? lengthCm = null,Object? widthCm = null,Object? heightCm = null,}) {
  return _then(ShippingParcel(
garmentType: null == garmentType ? _self.garmentType : garmentType // ignore: cast_nullable_to_non_nullable
as String,weightG: null == weightG ? _self.weightG : weightG // ignore: cast_nullable_to_non_nullable
as int,lengthCm: null == lengthCm ? _self.lengthCm : lengthCm // ignore: cast_nullable_to_non_nullable
as int,widthCm: null == widthCm ? _self.widthCm : widthCm // ignore: cast_nullable_to_non_nullable
as int,heightCm: null == heightCm ? _self.heightCm : heightCm // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [ShippingParcel].
extension ShippingParcelPatterns on ShippingParcel {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ShippingParcel value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ShippingParcel() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ShippingParcel value)  $default,){
final _that = this;
switch (_that) {
case _ShippingParcel():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ShippingParcel value)?  $default,){
final _that = this;
switch (_that) {
case _ShippingParcel() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String garmentType,  int weightG,  int lengthCm,  int widthCm,  int heightCm)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ShippingParcel() when $default != null:
return $default(_that.garmentType,_that.weightG,_that.lengthCm,_that.widthCm,_that.heightCm);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String garmentType,  int weightG,  int lengthCm,  int widthCm,  int heightCm)  $default,) {final _that = this;
switch (_that) {
case _ShippingParcel():
return $default(_that.garmentType,_that.weightG,_that.lengthCm,_that.widthCm,_that.heightCm);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String garmentType,  int weightG,  int lengthCm,  int widthCm,  int heightCm)?  $default,) {final _that = this;
switch (_that) {
case _ShippingParcel() when $default != null:
return $default(_that.garmentType,_that.weightG,_that.lengthCm,_that.widthCm,_that.heightCm);case _:
  return null;

}
}

}

/// @nodoc


class _ShippingParcel implements ShippingParcel {
  const _ShippingParcel({required this.garmentType, required this.weightG, required this.lengthCm, required this.widthCm, required this.heightCm});
  

@override final  String garmentType;
@override final  int weightG;
@override final  int lengthCm;
@override final  int widthCm;
@override final  int heightCm;

/// Create a copy of ShippingParcel
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ShippingParcelCopyWith<_ShippingParcel> get copyWith => __$ShippingParcelCopyWithImpl<_ShippingParcel>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _ShippingParcel&&(identical(other.garmentType, garmentType) || other.garmentType == garmentType)&&(identical(other.weightG, weightG) || other.weightG == weightG)&&(identical(other.lengthCm, lengthCm) || other.lengthCm == lengthCm)&&(identical(other.widthCm, widthCm) || other.widthCm == widthCm)&&(identical(other.heightCm, heightCm) || other.heightCm == heightCm));
}


@override
int get hashCode => Object.hash(runtimeType,garmentType,weightG,lengthCm,widthCm,heightCm);

@override
String toString() {
  return 'ShippingParcel(garmentType: $garmentType, weightG: $weightG, lengthCm: $lengthCm, widthCm: $widthCm, heightCm: $heightCm)';
}


}

/// @nodoc
abstract mixin class _$ShippingParcelCopyWith<$Res> implements $ShippingParcelCopyWith<$Res> {
  factory _$ShippingParcelCopyWith(_ShippingParcel value, $Res Function(_ShippingParcel) _then) = __$ShippingParcelCopyWithImpl;
@override @useResult
$Res call({
 String garmentType, int weightG, int lengthCm, int widthCm, int heightCm
});




}
/// @nodoc
class __$ShippingParcelCopyWithImpl<$Res>
    implements _$ShippingParcelCopyWith<$Res> {
  __$ShippingParcelCopyWithImpl(this._self, this._then);

  final _ShippingParcel _self;
  final $Res Function(_ShippingParcel) _then;

/// Create a copy of ShippingParcel
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? garmentType = null,Object? weightG = null,Object? lengthCm = null,Object? widthCm = null,Object? heightCm = null,}) {
  return _then(_ShippingParcel(
garmentType: null == garmentType ? _self.garmentType : garmentType // ignore: cast_nullable_to_non_nullable
as String,weightG: null == weightG ? _self.weightG : weightG // ignore: cast_nullable_to_non_nullable
as int,lengthCm: null == lengthCm ? _self.lengthCm : lengthCm // ignore: cast_nullable_to_non_nullable
as int,widthCm: null == widthCm ? _self.widthCm : widthCm // ignore: cast_nullable_to_non_nullable
as int,heightCm: null == heightCm ? _self.heightCm : heightCm // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc
mixin _$CustomsItem {

 String get description; String get hsCode; String get originCountry; int get quantity; int get declaredCents;
/// Create a copy of CustomsItem
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CustomsItemCopyWith<CustomsItem> get copyWith => _$CustomsItemCopyWithImpl<CustomsItem>(this as CustomsItem, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CustomsItem&&(identical(other.description, description) || other.description == description)&&(identical(other.hsCode, hsCode) || other.hsCode == hsCode)&&(identical(other.originCountry, originCountry) || other.originCountry == originCountry)&&(identical(other.quantity, quantity) || other.quantity == quantity)&&(identical(other.declaredCents, declaredCents) || other.declaredCents == declaredCents));
}


@override
int get hashCode => Object.hash(runtimeType,description,hsCode,originCountry,quantity,declaredCents);

@override
String toString() {
  return 'CustomsItem(description: $description, hsCode: $hsCode, originCountry: $originCountry, quantity: $quantity, declaredCents: $declaredCents)';
}


}

/// @nodoc
abstract mixin class $CustomsItemCopyWith<$Res>  {
  factory $CustomsItemCopyWith(CustomsItem value, $Res Function(CustomsItem) _then) = _$CustomsItemCopyWithImpl;
@useResult
$Res call({
 String description, String hsCode, String originCountry, int quantity, int declaredCents
});




}
/// @nodoc
class _$CustomsItemCopyWithImpl<$Res>
    implements $CustomsItemCopyWith<$Res> {
  _$CustomsItemCopyWithImpl(this._self, this._then);

  final CustomsItem _self;
  final $Res Function(CustomsItem) _then;

/// Create a copy of CustomsItem
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? description = null,Object? hsCode = null,Object? originCountry = null,Object? quantity = null,Object? declaredCents = null,}) {
  return _then(CustomsItem(
description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,hsCode: null == hsCode ? _self.hsCode : hsCode // ignore: cast_nullable_to_non_nullable
as String,originCountry: null == originCountry ? _self.originCountry : originCountry // ignore: cast_nullable_to_non_nullable
as String,quantity: null == quantity ? _self.quantity : quantity // ignore: cast_nullable_to_non_nullable
as int,declaredCents: null == declaredCents ? _self.declaredCents : declaredCents // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [CustomsItem].
extension CustomsItemPatterns on CustomsItem {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _CustomsItem value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _CustomsItem() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _CustomsItem value)  $default,){
final _that = this;
switch (_that) {
case _CustomsItem():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _CustomsItem value)?  $default,){
final _that = this;
switch (_that) {
case _CustomsItem() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String description,  String hsCode,  String originCountry,  int quantity,  int declaredCents)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _CustomsItem() when $default != null:
return $default(_that.description,_that.hsCode,_that.originCountry,_that.quantity,_that.declaredCents);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String description,  String hsCode,  String originCountry,  int quantity,  int declaredCents)  $default,) {final _that = this;
switch (_that) {
case _CustomsItem():
return $default(_that.description,_that.hsCode,_that.originCountry,_that.quantity,_that.declaredCents);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String description,  String hsCode,  String originCountry,  int quantity,  int declaredCents)?  $default,) {final _that = this;
switch (_that) {
case _CustomsItem() when $default != null:
return $default(_that.description,_that.hsCode,_that.originCountry,_that.quantity,_that.declaredCents);case _:
  return null;

}
}

}

/// @nodoc


class _CustomsItem implements CustomsItem {
  const _CustomsItem({required this.description, required this.hsCode, required this.originCountry, required this.quantity, required this.declaredCents});
  

@override final  String description;
@override final  String hsCode;
@override final  String originCountry;
@override final  int quantity;
@override final  int declaredCents;

/// Create a copy of CustomsItem
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$CustomsItemCopyWith<_CustomsItem> get copyWith => __$CustomsItemCopyWithImpl<_CustomsItem>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _CustomsItem&&(identical(other.description, description) || other.description == description)&&(identical(other.hsCode, hsCode) || other.hsCode == hsCode)&&(identical(other.originCountry, originCountry) || other.originCountry == originCountry)&&(identical(other.quantity, quantity) || other.quantity == quantity)&&(identical(other.declaredCents, declaredCents) || other.declaredCents == declaredCents));
}


@override
int get hashCode => Object.hash(runtimeType,description,hsCode,originCountry,quantity,declaredCents);

@override
String toString() {
  return 'CustomsItem(description: $description, hsCode: $hsCode, originCountry: $originCountry, quantity: $quantity, declaredCents: $declaredCents)';
}


}

/// @nodoc
abstract mixin class _$CustomsItemCopyWith<$Res> implements $CustomsItemCopyWith<$Res> {
  factory _$CustomsItemCopyWith(_CustomsItem value, $Res Function(_CustomsItem) _then) = __$CustomsItemCopyWithImpl;
@override @useResult
$Res call({
 String description, String hsCode, String originCountry, int quantity, int declaredCents
});




}
/// @nodoc
class __$CustomsItemCopyWithImpl<$Res>
    implements _$CustomsItemCopyWith<$Res> {
  __$CustomsItemCopyWithImpl(this._self, this._then);

  final _CustomsItem _self;
  final $Res Function(_CustomsItem) _then;

/// Create a copy of CustomsItem
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? description = null,Object? hsCode = null,Object? originCountry = null,Object? quantity = null,Object? declaredCents = null,}) {
  return _then(_CustomsItem(
description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,hsCode: null == hsCode ? _self.hsCode : hsCode // ignore: cast_nullable_to_non_nullable
as String,originCountry: null == originCountry ? _self.originCountry : originCountry // ignore: cast_nullable_to_non_nullable
as String,quantity: null == quantity ? _self.quantity : quantity // ignore: cast_nullable_to_non_nullable
as int,declaredCents: null == declaredCents ? _self.declaredCents : declaredCents // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

/// @nodoc
mixin _$ShippingRate {

 String get id; String get carrier; String get service; int get amountCents; int get insuranceCents; int get insuredCents; String get currency; int get etaMinDays; int get etaMaxDays; bool get dutiesIncluded; DateTime get expiresAt;
/// Create a copy of ShippingRate
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$ShippingRateCopyWith<ShippingRate> get copyWith => _$ShippingRateCopyWithImpl<ShippingRate>(this as ShippingRate, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is ShippingRate&&(identical(other.id, id) || other.id == id)&&(identical(other.carrier, carrier) || other.carrier == carrier)&&(identical(other.service, service) || other.service == service)&&(identical(other.amountCents, amountCents) || other.amountCents == amountCents)&&(identical(other.insuranceCents, insuranceCents) || other.insuranceCents == insuranceCents)&&(identical(other.insuredCents, insuredCents) || other.insuredCents == insuredCents)&&(identical(other.currency, currency) || other.currency == currency)&&(identical(other.etaMinDays, etaMinDays) || other.etaMinDays == etaMinDays)&&(identical(other.etaMaxDays, etaMaxDays) || other.etaMaxDays == etaMaxDays)&&(identical(other.dutiesIncluded, dutiesIncluded) || other.dutiesIncluded == dutiesIncluded)&&(identical(other.expiresAt, expiresAt) || other.expiresAt == expiresAt));
}


@override
int get hashCode => Object.hash(runtimeType,id,carrier,service,amountCents,insuranceCents,insuredCents,currency,etaMinDays,etaMaxDays,dutiesIncluded,expiresAt);

@override
String toString() {
  return 'ShippingRate(id: $id, carrier: $carrier, service: $service, amountCents: $amountCents, insuranceCents: $insuranceCents, insuredCents: $insuredCents, currency: $currency, etaMinDays: $etaMinDays, etaMaxDays: $etaMaxDays, dutiesIncluded: $dutiesIncluded, expiresAt: $expiresAt)';
}


}

/// @nodoc
abstract mixin class $ShippingRateCopyWith<$Res>  {
  factory $ShippingRateCopyWith(ShippingRate value, $Res Function(ShippingRate) _then) = _$ShippingRateCopyWithImpl;
@useResult
$Res call({
 String id, String carrier, String service, int amountCents, int insuranceCents, int insuredCents, String currency, int etaMinDays, int etaMaxDays, bool dutiesIncluded, DateTime expiresAt
});




}
/// @nodoc
class _$ShippingRateCopyWithImpl<$Res>
    implements $ShippingRateCopyWith<$Res> {
  _$ShippingRateCopyWithImpl(this._self, this._then);

  final ShippingRate _self;
  final $Res Function(ShippingRate) _then;

/// Create a copy of ShippingRate
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? id = null,Object? carrier = null,Object? service = null,Object? amountCents = null,Object? insuranceCents = null,Object? insuredCents = null,Object? currency = null,Object? etaMinDays = null,Object? etaMaxDays = null,Object? dutiesIncluded = null,Object? expiresAt = null,}) {
  return _then(ShippingRate(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,carrier: null == carrier ? _self.carrier : carrier // ignore: cast_nullable_to_non_nullable
as String,service: null == service ? _self.service : service // ignore: cast_nullable_to_non_nullable
as String,amountCents: null == amountCents ? _self.amountCents : amountCents // ignore: cast_nullable_to_non_nullable
as int,insuranceCents: null == insuranceCents ? _self.insuranceCents : insuranceCents // ignore: cast_nullable_to_non_nullable
as int,insuredCents: null == insuredCents ? _self.insuredCents : insuredCents // ignore: cast_nullable_to_non_nullable
as int,currency: null == currency ? _self.currency : currency // ignore: cast_nullable_to_non_nullable
as String,etaMinDays: null == etaMinDays ? _self.etaMinDays : etaMinDays // ignore: cast_nullable_to_non_nullable
as int,etaMaxDays: null == etaMaxDays ? _self.etaMaxDays : etaMaxDays // ignore: cast_nullable_to_non_nullable
as int,dutiesIncluded: null == dutiesIncluded ? _self.dutiesIncluded : dutiesIncluded // ignore: cast_nullable_to_non_nullable
as bool,expiresAt: null == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}

}


/// Adds pattern-matching-related methods to [ShippingRate].
extension ShippingRatePatterns on ShippingRate {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _ShippingRate value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _ShippingRate() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _ShippingRate value)  $default,){
final _that = this;
switch (_that) {
case _ShippingRate():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _ShippingRate value)?  $default,){
final _that = this;
switch (_that) {
case _ShippingRate() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String id,  String carrier,  String service,  int amountCents,  int insuranceCents,  int insuredCents,  String currency,  int etaMinDays,  int etaMaxDays,  bool dutiesIncluded,  DateTime expiresAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _ShippingRate() when $default != null:
return $default(_that.id,_that.carrier,_that.service,_that.amountCents,_that.insuranceCents,_that.insuredCents,_that.currency,_that.etaMinDays,_that.etaMaxDays,_that.dutiesIncluded,_that.expiresAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String id,  String carrier,  String service,  int amountCents,  int insuranceCents,  int insuredCents,  String currency,  int etaMinDays,  int etaMaxDays,  bool dutiesIncluded,  DateTime expiresAt)  $default,) {final _that = this;
switch (_that) {
case _ShippingRate():
return $default(_that.id,_that.carrier,_that.service,_that.amountCents,_that.insuranceCents,_that.insuredCents,_that.currency,_that.etaMinDays,_that.etaMaxDays,_that.dutiesIncluded,_that.expiresAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String id,  String carrier,  String service,  int amountCents,  int insuranceCents,  int insuredCents,  String currency,  int etaMinDays,  int etaMaxDays,  bool dutiesIncluded,  DateTime expiresAt)?  $default,) {final _that = this;
switch (_that) {
case _ShippingRate() when $default != null:
return $default(_that.id,_that.carrier,_that.service,_that.amountCents,_that.insuranceCents,_that.insuredCents,_that.currency,_that.etaMinDays,_that.etaMaxDays,_that.dutiesIncluded,_that.expiresAt);case _:
  return null;

}
}

}

/// @nodoc


class _ShippingRate implements ShippingRate {
  const _ShippingRate({required this.id, required this.carrier, required this.service, required this.amountCents, required this.insuranceCents, required this.insuredCents, required this.currency, required this.etaMinDays, required this.etaMaxDays, required this.dutiesIncluded, required this.expiresAt});
  

@override final  String id;
@override final  String carrier;
@override final  String service;
@override final  int amountCents;
@override final  int insuranceCents;
@override final  int insuredCents;
@override final  String currency;
@override final  int etaMinDays;
@override final  int etaMaxDays;
@override final  bool dutiesIncluded;
@override final  DateTime expiresAt;

/// Create a copy of ShippingRate
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$ShippingRateCopyWith<_ShippingRate> get copyWith => __$ShippingRateCopyWithImpl<_ShippingRate>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _ShippingRate&&(identical(other.id, id) || other.id == id)&&(identical(other.carrier, carrier) || other.carrier == carrier)&&(identical(other.service, service) || other.service == service)&&(identical(other.amountCents, amountCents) || other.amountCents == amountCents)&&(identical(other.insuranceCents, insuranceCents) || other.insuranceCents == insuranceCents)&&(identical(other.insuredCents, insuredCents) || other.insuredCents == insuredCents)&&(identical(other.currency, currency) || other.currency == currency)&&(identical(other.etaMinDays, etaMinDays) || other.etaMinDays == etaMinDays)&&(identical(other.etaMaxDays, etaMaxDays) || other.etaMaxDays == etaMaxDays)&&(identical(other.dutiesIncluded, dutiesIncluded) || other.dutiesIncluded == dutiesIncluded)&&(identical(other.expiresAt, expiresAt) || other.expiresAt == expiresAt));
}


@override
int get hashCode => Object.hash(runtimeType,id,carrier,service,amountCents,insuranceCents,insuredCents,currency,etaMinDays,etaMaxDays,dutiesIncluded,expiresAt);

@override
String toString() {
  return 'ShippingRate(id: $id, carrier: $carrier, service: $service, amountCents: $amountCents, insuranceCents: $insuranceCents, insuredCents: $insuredCents, currency: $currency, etaMinDays: $etaMinDays, etaMaxDays: $etaMaxDays, dutiesIncluded: $dutiesIncluded, expiresAt: $expiresAt)';
}


}

/// @nodoc
abstract mixin class _$ShippingRateCopyWith<$Res> implements $ShippingRateCopyWith<$Res> {
  factory _$ShippingRateCopyWith(_ShippingRate value, $Res Function(_ShippingRate) _then) = __$ShippingRateCopyWithImpl;
@override @useResult
$Res call({
 String id, String carrier, String service, int amountCents, int insuranceCents, int insuredCents, String currency, int etaMinDays, int etaMaxDays, bool dutiesIncluded, DateTime expiresAt
});




}
/// @nodoc
class __$ShippingRateCopyWithImpl<$Res>
    implements _$ShippingRateCopyWith<$Res> {
  __$ShippingRateCopyWithImpl(this._self, this._then);

  final _ShippingRate _self;
  final $Res Function(_ShippingRate) _then;

/// Create a copy of ShippingRate
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? id = null,Object? carrier = null,Object? service = null,Object? amountCents = null,Object? insuranceCents = null,Object? insuredCents = null,Object? currency = null,Object? etaMinDays = null,Object? etaMaxDays = null,Object? dutiesIncluded = null,Object? expiresAt = null,}) {
  return _then(_ShippingRate(
id: null == id ? _self.id : id // ignore: cast_nullable_to_non_nullable
as String,carrier: null == carrier ? _self.carrier : carrier // ignore: cast_nullable_to_non_nullable
as String,service: null == service ? _self.service : service // ignore: cast_nullable_to_non_nullable
as String,amountCents: null == amountCents ? _self.amountCents : amountCents // ignore: cast_nullable_to_non_nullable
as int,insuranceCents: null == insuranceCents ? _self.insuranceCents : insuranceCents // ignore: cast_nullable_to_non_nullable
as int,insuredCents: null == insuredCents ? _self.insuredCents : insuredCents // ignore: cast_nullable_to_non_nullable
as int,currency: null == currency ? _self.currency : currency // ignore: cast_nullable_to_non_nullable
as String,etaMinDays: null == etaMinDays ? _self.etaMinDays : etaMinDays // ignore: cast_nullable_to_non_nullable
as int,etaMaxDays: null == etaMaxDays ? _self.etaMaxDays : etaMaxDays // ignore: cast_nullable_to_non_nullable
as int,dutiesIncluded: null == dutiesIncluded ? _self.dutiesIncluded : dutiesIncluded // ignore: cast_nullable_to_non_nullable
as bool,expiresAt: null == expiresAt ? _self.expiresAt : expiresAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}


}

/// @nodoc
mixin _$TrackingEvent {

 String get key; ShipmentStatus get status; String get description; String get location; DateTime get occurredAt;
/// Create a copy of TrackingEvent
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$TrackingEventCopyWith<TrackingEvent> get copyWith => _$TrackingEventCopyWithImpl<TrackingEvent>(this as TrackingEvent, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is TrackingEvent&&(identical(other.key, key) || other.key == key)&&(identical(other.status, status) || other.status == status)&&(identical(other.description, description) || other.description == description)&&(identical(other.location, location) || other.location == location)&&(identical(other.occurredAt, occurredAt) || other.occurredAt == occurredAt));
}


@override
int get hashCode => Object.hash(runtimeType,key,status,description,location,occurredAt);

@override
String toString() {
  return 'TrackingEvent(key: $key, status: $status, description: $description, location: $location, occurredAt: $occurredAt)';
}


}

/// @nodoc
abstract mixin class $TrackingEventCopyWith<$Res>  {
  factory $TrackingEventCopyWith(TrackingEvent value, $Res Function(TrackingEvent) _then) = _$TrackingEventCopyWithImpl;
@useResult
$Res call({
 String key, ShipmentStatus status, String description, String location, DateTime occurredAt
});




}
/// @nodoc
class _$TrackingEventCopyWithImpl<$Res>
    implements $TrackingEventCopyWith<$Res> {
  _$TrackingEventCopyWithImpl(this._self, this._then);

  final TrackingEvent _self;
  final $Res Function(TrackingEvent) _then;

/// Create a copy of TrackingEvent
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? key = null,Object? status = null,Object? description = null,Object? location = null,Object? occurredAt = null,}) {
  return _then(TrackingEvent(
key: null == key ? _self.key : key // ignore: cast_nullable_to_non_nullable
as String,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as ShipmentStatus,description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,location: null == location ? _self.location : location // ignore: cast_nullable_to_non_nullable
as String,occurredAt: null == occurredAt ? _self.occurredAt : occurredAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}

}


/// Adds pattern-matching-related methods to [TrackingEvent].
extension TrackingEventPatterns on TrackingEvent {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _TrackingEvent value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _TrackingEvent() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _TrackingEvent value)  $default,){
final _that = this;
switch (_that) {
case _TrackingEvent():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _TrackingEvent value)?  $default,){
final _that = this;
switch (_that) {
case _TrackingEvent() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String key,  ShipmentStatus status,  String description,  String location,  DateTime occurredAt)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _TrackingEvent() when $default != null:
return $default(_that.key,_that.status,_that.description,_that.location,_that.occurredAt);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String key,  ShipmentStatus status,  String description,  String location,  DateTime occurredAt)  $default,) {final _that = this;
switch (_that) {
case _TrackingEvent():
return $default(_that.key,_that.status,_that.description,_that.location,_that.occurredAt);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String key,  ShipmentStatus status,  String description,  String location,  DateTime occurredAt)?  $default,) {final _that = this;
switch (_that) {
case _TrackingEvent() when $default != null:
return $default(_that.key,_that.status,_that.description,_that.location,_that.occurredAt);case _:
  return null;

}
}

}

/// @nodoc


class _TrackingEvent implements TrackingEvent {
  const _TrackingEvent({required this.key, required this.status, required this.description, required this.location, required this.occurredAt});
  

@override final  String key;
@override final  ShipmentStatus status;
@override final  String description;
@override final  String location;
@override final  DateTime occurredAt;

/// Create a copy of TrackingEvent
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$TrackingEventCopyWith<_TrackingEvent> get copyWith => __$TrackingEventCopyWithImpl<_TrackingEvent>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _TrackingEvent&&(identical(other.key, key) || other.key == key)&&(identical(other.status, status) || other.status == status)&&(identical(other.description, description) || other.description == description)&&(identical(other.location, location) || other.location == location)&&(identical(other.occurredAt, occurredAt) || other.occurredAt == occurredAt));
}


@override
int get hashCode => Object.hash(runtimeType,key,status,description,location,occurredAt);

@override
String toString() {
  return 'TrackingEvent(key: $key, status: $status, description: $description, location: $location, occurredAt: $occurredAt)';
}


}

/// @nodoc
abstract mixin class _$TrackingEventCopyWith<$Res> implements $TrackingEventCopyWith<$Res> {
  factory _$TrackingEventCopyWith(_TrackingEvent value, $Res Function(_TrackingEvent) _then) = __$TrackingEventCopyWithImpl;
@override @useResult
$Res call({
 String key, ShipmentStatus status, String description, String location, DateTime occurredAt
});




}
/// @nodoc
class __$TrackingEventCopyWithImpl<$Res>
    implements _$TrackingEventCopyWith<$Res> {
  __$TrackingEventCopyWithImpl(this._self, this._then);

  final _TrackingEvent _self;
  final $Res Function(_TrackingEvent) _then;

/// Create a copy of TrackingEvent
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? key = null,Object? status = null,Object? description = null,Object? location = null,Object? occurredAt = null,}) {
  return _then(_TrackingEvent(
key: null == key ? _self.key : key // ignore: cast_nullable_to_non_nullable
as String,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as ShipmentStatus,description: null == description ? _self.description : description // ignore: cast_nullable_to_non_nullable
as String,location: null == location ? _self.location : location // ignore: cast_nullable_to_non_nullable
as String,occurredAt: null == occurredAt ? _self.occurredAt : occurredAt // ignore: cast_nullable_to_non_nullable
as DateTime,
  ));
}


}

/// @nodoc
mixin _$OrderShipping {

 bool get international; String get currency; List<ShippingRate> get rates; DutiesPayer get dutiesPayer; String get dutiesNote; ShipmentStatus get status; List<TrackingEvent> get events; List<CustomsItem> get customs; ShippingRate? get selected; ShippingParcel? get parcel; String? get carrier; String? get trackingNumber; String? get trackingUrl; String? get labelUrl; String? get labelFormat; String? get invoiceUrl;
/// Create a copy of OrderShipping
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$OrderShippingCopyWith<OrderShipping> get copyWith => _$OrderShippingCopyWithImpl<OrderShipping>(this as OrderShipping, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is OrderShipping&&(identical(other.international, international) || other.international == international)&&(identical(other.currency, currency) || other.currency == currency)&&const DeepCollectionEquality().equals(other.rates, rates)&&(identical(other.dutiesPayer, dutiesPayer) || other.dutiesPayer == dutiesPayer)&&(identical(other.dutiesNote, dutiesNote) || other.dutiesNote == dutiesNote)&&(identical(other.status, status) || other.status == status)&&const DeepCollectionEquality().equals(other.events, events)&&const DeepCollectionEquality().equals(other.customs, customs)&&(identical(other.selected, selected) || other.selected == selected)&&(identical(other.parcel, parcel) || other.parcel == parcel)&&(identical(other.carrier, carrier) || other.carrier == carrier)&&(identical(other.trackingNumber, trackingNumber) || other.trackingNumber == trackingNumber)&&(identical(other.trackingUrl, trackingUrl) || other.trackingUrl == trackingUrl)&&(identical(other.labelUrl, labelUrl) || other.labelUrl == labelUrl)&&(identical(other.labelFormat, labelFormat) || other.labelFormat == labelFormat)&&(identical(other.invoiceUrl, invoiceUrl) || other.invoiceUrl == invoiceUrl));
}


@override
int get hashCode => Object.hash(runtimeType,international,currency,const DeepCollectionEquality().hash(rates),dutiesPayer,dutiesNote,status,const DeepCollectionEquality().hash(events),const DeepCollectionEquality().hash(customs),selected,parcel,carrier,trackingNumber,trackingUrl,labelUrl,labelFormat,invoiceUrl);

@override
String toString() {
  return 'OrderShipping(international: $international, currency: $currency, rates: $rates, dutiesPayer: $dutiesPayer, dutiesNote: $dutiesNote, status: $status, events: $events, customs: $customs, selected: $selected, parcel: $parcel, carrier: $carrier, trackingNumber: $trackingNumber, trackingUrl: $trackingUrl, labelUrl: $labelUrl, labelFormat: $labelFormat, invoiceUrl: $invoiceUrl)';
}


}

/// @nodoc
abstract mixin class $OrderShippingCopyWith<$Res>  {
  factory $OrderShippingCopyWith(OrderShipping value, $Res Function(OrderShipping) _then) = _$OrderShippingCopyWithImpl;
@useResult
$Res call({
 bool international, String currency, List<ShippingRate> rates, DutiesPayer dutiesPayer, String dutiesNote, ShipmentStatus status, List<TrackingEvent> events, List<CustomsItem> customs, ShippingRate? selected, ShippingParcel? parcel, String? carrier, String? trackingNumber, String? trackingUrl, String? labelUrl, String? labelFormat, String? invoiceUrl
});


$ShippingRateCopyWith<$Res>? get selected;$ShippingParcelCopyWith<$Res>? get parcel;

}
/// @nodoc
class _$OrderShippingCopyWithImpl<$Res>
    implements $OrderShippingCopyWith<$Res> {
  _$OrderShippingCopyWithImpl(this._self, this._then);

  final OrderShipping _self;
  final $Res Function(OrderShipping) _then;

/// Create a copy of OrderShipping
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? international = null,Object? currency = null,Object? rates = null,Object? dutiesPayer = null,Object? dutiesNote = null,Object? status = null,Object? events = null,Object? customs = null,Object? selected = freezed,Object? parcel = freezed,Object? carrier = freezed,Object? trackingNumber = freezed,Object? trackingUrl = freezed,Object? labelUrl = freezed,Object? labelFormat = freezed,Object? invoiceUrl = freezed,}) {
  return _then(OrderShipping(
international: null == international ? _self.international : international // ignore: cast_nullable_to_non_nullable
as bool,currency: null == currency ? _self.currency : currency // ignore: cast_nullable_to_non_nullable
as String,rates: null == rates ? _self.rates : rates // ignore: cast_nullable_to_non_nullable
as List<ShippingRate>,dutiesPayer: null == dutiesPayer ? _self.dutiesPayer : dutiesPayer // ignore: cast_nullable_to_non_nullable
as DutiesPayer,dutiesNote: null == dutiesNote ? _self.dutiesNote : dutiesNote // ignore: cast_nullable_to_non_nullable
as String,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as ShipmentStatus,events: null == events ? _self.events : events // ignore: cast_nullable_to_non_nullable
as List<TrackingEvent>,customs: null == customs ? _self.customs : customs // ignore: cast_nullable_to_non_nullable
as List<CustomsItem>,selected: freezed == selected ? _self.selected : selected // ignore: cast_nullable_to_non_nullable
as ShippingRate?,parcel: freezed == parcel ? _self.parcel : parcel // ignore: cast_nullable_to_non_nullable
as ShippingParcel?,carrier: freezed == carrier ? _self.carrier : carrier // ignore: cast_nullable_to_non_nullable
as String?,trackingNumber: freezed == trackingNumber ? _self.trackingNumber : trackingNumber // ignore: cast_nullable_to_non_nullable
as String?,trackingUrl: freezed == trackingUrl ? _self.trackingUrl : trackingUrl // ignore: cast_nullable_to_non_nullable
as String?,labelUrl: freezed == labelUrl ? _self.labelUrl : labelUrl // ignore: cast_nullable_to_non_nullable
as String?,labelFormat: freezed == labelFormat ? _self.labelFormat : labelFormat // ignore: cast_nullable_to_non_nullable
as String?,invoiceUrl: freezed == invoiceUrl ? _self.invoiceUrl : invoiceUrl // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}
/// Create a copy of OrderShipping
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ShippingRateCopyWith<$Res>? get selected {
    if (_self.selected == null) {
    return null;
  }

  return $ShippingRateCopyWith<$Res>(_self.selected!, (value) {
    return _then(_self.copyWith(selected: value));
  });
}/// Create a copy of OrderShipping
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ShippingParcelCopyWith<$Res>? get parcel {
    if (_self.parcel == null) {
    return null;
  }

  return $ShippingParcelCopyWith<$Res>(_self.parcel!, (value) {
    return _then(_self.copyWith(parcel: value));
  });
}
}


/// Adds pattern-matching-related methods to [OrderShipping].
extension OrderShippingPatterns on OrderShipping {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _OrderShipping value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _OrderShipping() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _OrderShipping value)  $default,){
final _that = this;
switch (_that) {
case _OrderShipping():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _OrderShipping value)?  $default,){
final _that = this;
switch (_that) {
case _OrderShipping() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( bool international,  String currency,  List<ShippingRate> rates,  DutiesPayer dutiesPayer,  String dutiesNote,  ShipmentStatus status,  List<TrackingEvent> events,  List<CustomsItem> customs,  ShippingRate? selected,  ShippingParcel? parcel,  String? carrier,  String? trackingNumber,  String? trackingUrl,  String? labelUrl,  String? labelFormat,  String? invoiceUrl)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _OrderShipping() when $default != null:
return $default(_that.international,_that.currency,_that.rates,_that.dutiesPayer,_that.dutiesNote,_that.status,_that.events,_that.customs,_that.selected,_that.parcel,_that.carrier,_that.trackingNumber,_that.trackingUrl,_that.labelUrl,_that.labelFormat,_that.invoiceUrl);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( bool international,  String currency,  List<ShippingRate> rates,  DutiesPayer dutiesPayer,  String dutiesNote,  ShipmentStatus status,  List<TrackingEvent> events,  List<CustomsItem> customs,  ShippingRate? selected,  ShippingParcel? parcel,  String? carrier,  String? trackingNumber,  String? trackingUrl,  String? labelUrl,  String? labelFormat,  String? invoiceUrl)  $default,) {final _that = this;
switch (_that) {
case _OrderShipping():
return $default(_that.international,_that.currency,_that.rates,_that.dutiesPayer,_that.dutiesNote,_that.status,_that.events,_that.customs,_that.selected,_that.parcel,_that.carrier,_that.trackingNumber,_that.trackingUrl,_that.labelUrl,_that.labelFormat,_that.invoiceUrl);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( bool international,  String currency,  List<ShippingRate> rates,  DutiesPayer dutiesPayer,  String dutiesNote,  ShipmentStatus status,  List<TrackingEvent> events,  List<CustomsItem> customs,  ShippingRate? selected,  ShippingParcel? parcel,  String? carrier,  String? trackingNumber,  String? trackingUrl,  String? labelUrl,  String? labelFormat,  String? invoiceUrl)?  $default,) {final _that = this;
switch (_that) {
case _OrderShipping() when $default != null:
return $default(_that.international,_that.currency,_that.rates,_that.dutiesPayer,_that.dutiesNote,_that.status,_that.events,_that.customs,_that.selected,_that.parcel,_that.carrier,_that.trackingNumber,_that.trackingUrl,_that.labelUrl,_that.labelFormat,_that.invoiceUrl);case _:
  return null;

}
}

}

/// @nodoc


class _OrderShipping implements OrderShipping {
  const _OrderShipping({required this.international, required this.currency, required  List<ShippingRate> rates, required this.dutiesPayer, required this.dutiesNote, required this.status, required  List<TrackingEvent> events, required  List<CustomsItem> customs, this.selected, this.parcel, this.carrier, this.trackingNumber, this.trackingUrl, this.labelUrl, this.labelFormat, this.invoiceUrl}): _rates = rates,_events = events,_customs = customs;
  

@override final  bool international;
@override final  String currency;
 final  List<ShippingRate> _rates;
@override List<ShippingRate> get rates {
  if (_rates is EqualUnmodifiableListView) return _rates;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_rates);
}

@override final  DutiesPayer dutiesPayer;
@override final  String dutiesNote;
@override final  ShipmentStatus status;
 final  List<TrackingEvent> _events;
@override List<TrackingEvent> get events {
  if (_events is EqualUnmodifiableListView) return _events;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_events);
}

 final  List<CustomsItem> _customs;
@override List<CustomsItem> get customs {
  if (_customs is EqualUnmodifiableListView) return _customs;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_customs);
}

@override final  ShippingRate? selected;
@override final  ShippingParcel? parcel;
@override final  String? carrier;
@override final  String? trackingNumber;
@override final  String? trackingUrl;
@override final  String? labelUrl;
@override final  String? labelFormat;
@override final  String? invoiceUrl;

/// Create a copy of OrderShipping
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$OrderShippingCopyWith<_OrderShipping> get copyWith => __$OrderShippingCopyWithImpl<_OrderShipping>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _OrderShipping&&(identical(other.international, international) || other.international == international)&&(identical(other.currency, currency) || other.currency == currency)&&const DeepCollectionEquality().equals(other._rates, _rates)&&(identical(other.dutiesPayer, dutiesPayer) || other.dutiesPayer == dutiesPayer)&&(identical(other.dutiesNote, dutiesNote) || other.dutiesNote == dutiesNote)&&(identical(other.status, status) || other.status == status)&&const DeepCollectionEquality().equals(other._events, _events)&&const DeepCollectionEquality().equals(other._customs, _customs)&&(identical(other.selected, selected) || other.selected == selected)&&(identical(other.parcel, parcel) || other.parcel == parcel)&&(identical(other.carrier, carrier) || other.carrier == carrier)&&(identical(other.trackingNumber, trackingNumber) || other.trackingNumber == trackingNumber)&&(identical(other.trackingUrl, trackingUrl) || other.trackingUrl == trackingUrl)&&(identical(other.labelUrl, labelUrl) || other.labelUrl == labelUrl)&&(identical(other.labelFormat, labelFormat) || other.labelFormat == labelFormat)&&(identical(other.invoiceUrl, invoiceUrl) || other.invoiceUrl == invoiceUrl));
}


@override
int get hashCode => Object.hash(runtimeType,international,currency,const DeepCollectionEquality().hash(_rates),dutiesPayer,dutiesNote,status,const DeepCollectionEquality().hash(_events),const DeepCollectionEquality().hash(_customs),selected,parcel,carrier,trackingNumber,trackingUrl,labelUrl,labelFormat,invoiceUrl);

@override
String toString() {
  return 'OrderShipping(international: $international, currency: $currency, rates: $rates, dutiesPayer: $dutiesPayer, dutiesNote: $dutiesNote, status: $status, events: $events, customs: $customs, selected: $selected, parcel: $parcel, carrier: $carrier, trackingNumber: $trackingNumber, trackingUrl: $trackingUrl, labelUrl: $labelUrl, labelFormat: $labelFormat, invoiceUrl: $invoiceUrl)';
}


}

/// @nodoc
abstract mixin class _$OrderShippingCopyWith<$Res> implements $OrderShippingCopyWith<$Res> {
  factory _$OrderShippingCopyWith(_OrderShipping value, $Res Function(_OrderShipping) _then) = __$OrderShippingCopyWithImpl;
@override @useResult
$Res call({
 bool international, String currency, List<ShippingRate> rates, DutiesPayer dutiesPayer, String dutiesNote, ShipmentStatus status, List<TrackingEvent> events, List<CustomsItem> customs, ShippingRate? selected, ShippingParcel? parcel, String? carrier, String? trackingNumber, String? trackingUrl, String? labelUrl, String? labelFormat, String? invoiceUrl
});


@override $ShippingRateCopyWith<$Res>? get selected;@override $ShippingParcelCopyWith<$Res>? get parcel;

}
/// @nodoc
class __$OrderShippingCopyWithImpl<$Res>
    implements _$OrderShippingCopyWith<$Res> {
  __$OrderShippingCopyWithImpl(this._self, this._then);

  final _OrderShipping _self;
  final $Res Function(_OrderShipping) _then;

/// Create a copy of OrderShipping
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? international = null,Object? currency = null,Object? rates = null,Object? dutiesPayer = null,Object? dutiesNote = null,Object? status = null,Object? events = null,Object? customs = null,Object? selected = freezed,Object? parcel = freezed,Object? carrier = freezed,Object? trackingNumber = freezed,Object? trackingUrl = freezed,Object? labelUrl = freezed,Object? labelFormat = freezed,Object? invoiceUrl = freezed,}) {
  return _then(_OrderShipping(
international: null == international ? _self.international : international // ignore: cast_nullable_to_non_nullable
as bool,currency: null == currency ? _self.currency : currency // ignore: cast_nullable_to_non_nullable
as String,rates: null == rates ? _self._rates : rates // ignore: cast_nullable_to_non_nullable
as List<ShippingRate>,dutiesPayer: null == dutiesPayer ? _self.dutiesPayer : dutiesPayer // ignore: cast_nullable_to_non_nullable
as DutiesPayer,dutiesNote: null == dutiesNote ? _self.dutiesNote : dutiesNote // ignore: cast_nullable_to_non_nullable
as String,status: null == status ? _self.status : status // ignore: cast_nullable_to_non_nullable
as ShipmentStatus,events: null == events ? _self._events : events // ignore: cast_nullable_to_non_nullable
as List<TrackingEvent>,customs: null == customs ? _self._customs : customs // ignore: cast_nullable_to_non_nullable
as List<CustomsItem>,selected: freezed == selected ? _self.selected : selected // ignore: cast_nullable_to_non_nullable
as ShippingRate?,parcel: freezed == parcel ? _self.parcel : parcel // ignore: cast_nullable_to_non_nullable
as ShippingParcel?,carrier: freezed == carrier ? _self.carrier : carrier // ignore: cast_nullable_to_non_nullable
as String?,trackingNumber: freezed == trackingNumber ? _self.trackingNumber : trackingNumber // ignore: cast_nullable_to_non_nullable
as String?,trackingUrl: freezed == trackingUrl ? _self.trackingUrl : trackingUrl // ignore: cast_nullable_to_non_nullable
as String?,labelUrl: freezed == labelUrl ? _self.labelUrl : labelUrl // ignore: cast_nullable_to_non_nullable
as String?,labelFormat: freezed == labelFormat ? _self.labelFormat : labelFormat // ignore: cast_nullable_to_non_nullable
as String?,invoiceUrl: freezed == invoiceUrl ? _self.invoiceUrl : invoiceUrl // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

/// Create a copy of OrderShipping
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ShippingRateCopyWith<$Res>? get selected {
    if (_self.selected == null) {
    return null;
  }

  return $ShippingRateCopyWith<$Res>(_self.selected!, (value) {
    return _then(_self.copyWith(selected: value));
  });
}/// Create a copy of OrderShipping
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$ShippingParcelCopyWith<$Res>? get parcel {
    if (_self.parcel == null) {
    return null;
  }

  return $ShippingParcelCopyWith<$Res>(_self.parcel!, (value) {
    return _then(_self.copyWith(parcel: value));
  });
}
}

// dart format on
