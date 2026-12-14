// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'capture_view_model.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$CaptureState {

 CaptureStep get step;/// The pose the viewfinder is capturing ("Pose 1 of 2"/"Pose 2 of 2"
/// over-media bar title, M-9).
 CapturePose get pose;/// The camera acquired and previewing.
 bool get cameraReady;/// A hardware camera is open but has not read a frame yet: the view is
/// neither ready nor timed until its first light reading, so a camera that
/// shows nothing is never called ready.
 bool get awaitingLight;/// The lens in use and whether the device has another to switch to.
 CameraFacing get facing; bool get canFlip;/// The Timer chip: off (default, Figma) only the shutter captures; on, the
/// viewfinder arms the 3-2-1 by itself after the searching beat.
 bool get autoTimer;/// The view is too dark to measure: the shutter and the timer wait for
/// better light.
 bool get tooDark;/// Non-null while the 3-2-1 runs (MI-12).
 CountdownCount? get countdown;/// Accepted frames — a pose-2 QC failure keeps [frontPhoto] (M-10:
/// an accepted pose is never discarded; the retake resubmits it
/// with the fresh side frame).
 CapturePhoto? get frontPhoto; CapturePhoto? get sidePhoto;/// Height is canonical cm; how it is entered and read is the account's
/// height unit (C68). Pre-filled from the newest session — when on file,
/// the height step is skipped (flows/vault.md §1). [unit] is the
/// measurements list's unit.
 double? get heightCm; MeasureUnit get unit; bool get heightInvalid;/// R38: the optional weight beside the height, canonical kg; null when
/// left empty (the result then says it is less accurate).
 double? get weightKg;/// Set when a submit came back to the height step without a result.
 CaptureNotice? get notice;/// The `pending_save` result (results step).
 MeasurementSession? get session;/// The field set [session] was measured with; the results switch re-reads
/// the photos with the other one.
 MeasurementTemplate? get template;/// First-failure-only QC wire code + its failing pose (qc-fail step).
 String? get qcFailCode; CapturePose? get qcFailPose;/// The gateway's sentence for a refusal it answers before QC.
 String? get qcFailMessage;/// Why the photos were not measured (unavailable step), and the API's
/// sentence where the state shows it as given.
 CaptureProblem? get problem; String? get problemMessage;/// The safety check is starting after a quiet spell; the processing step
/// says so while the photos are sent again.
 bool get safetyStarting; bool get saving;/// Save landed — the screen routes to the vault (C7).
 bool get saved;
/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$CaptureStateCopyWith<CaptureState> get copyWith => _$CaptureStateCopyWithImpl<CaptureState>(this as CaptureState, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is CaptureState&&(identical(other.step, step) || other.step == step)&&(identical(other.pose, pose) || other.pose == pose)&&(identical(other.cameraReady, cameraReady) || other.cameraReady == cameraReady)&&(identical(other.awaitingLight, awaitingLight) || other.awaitingLight == awaitingLight)&&(identical(other.facing, facing) || other.facing == facing)&&(identical(other.canFlip, canFlip) || other.canFlip == canFlip)&&(identical(other.autoTimer, autoTimer) || other.autoTimer == autoTimer)&&(identical(other.tooDark, tooDark) || other.tooDark == tooDark)&&(identical(other.countdown, countdown) || other.countdown == countdown)&&(identical(other.frontPhoto, frontPhoto) || other.frontPhoto == frontPhoto)&&(identical(other.sidePhoto, sidePhoto) || other.sidePhoto == sidePhoto)&&(identical(other.heightCm, heightCm) || other.heightCm == heightCm)&&(identical(other.unit, unit) || other.unit == unit)&&(identical(other.heightInvalid, heightInvalid) || other.heightInvalid == heightInvalid)&&(identical(other.weightKg, weightKg) || other.weightKg == weightKg)&&(identical(other.notice, notice) || other.notice == notice)&&(identical(other.session, session) || other.session == session)&&(identical(other.template, template) || other.template == template)&&(identical(other.qcFailCode, qcFailCode) || other.qcFailCode == qcFailCode)&&(identical(other.qcFailPose, qcFailPose) || other.qcFailPose == qcFailPose)&&(identical(other.qcFailMessage, qcFailMessage) || other.qcFailMessage == qcFailMessage)&&(identical(other.problem, problem) || other.problem == problem)&&(identical(other.problemMessage, problemMessage) || other.problemMessage == problemMessage)&&(identical(other.safetyStarting, safetyStarting) || other.safetyStarting == safetyStarting)&&(identical(other.saving, saving) || other.saving == saving)&&(identical(other.saved, saved) || other.saved == saved));
}


@override
int get hashCode => Object.hashAll([runtimeType,step,pose,cameraReady,awaitingLight,facing,canFlip,autoTimer,tooDark,countdown,frontPhoto,sidePhoto,heightCm,unit,heightInvalid,weightKg,notice,session,template,qcFailCode,qcFailPose,qcFailMessage,problem,problemMessage,safetyStarting,saving,saved]);

@override
String toString() {
  return 'CaptureState(step: $step, pose: $pose, cameraReady: $cameraReady, awaitingLight: $awaitingLight, facing: $facing, canFlip: $canFlip, autoTimer: $autoTimer, tooDark: $tooDark, countdown: $countdown, frontPhoto: $frontPhoto, sidePhoto: $sidePhoto, heightCm: $heightCm, unit: $unit, heightInvalid: $heightInvalid, weightKg: $weightKg, notice: $notice, session: $session, template: $template, qcFailCode: $qcFailCode, qcFailPose: $qcFailPose, qcFailMessage: $qcFailMessage, problem: $problem, problemMessage: $problemMessage, safetyStarting: $safetyStarting, saving: $saving, saved: $saved)';
}


}

/// @nodoc
abstract mixin class $CaptureStateCopyWith<$Res>  {
  factory $CaptureStateCopyWith(CaptureState value, $Res Function(CaptureState) _then) = _$CaptureStateCopyWithImpl;
@useResult
$Res call({
 CaptureStep step, CapturePose pose, bool cameraReady, bool awaitingLight, CameraFacing facing, bool canFlip, bool autoTimer, bool tooDark, CountdownCount? countdown, CapturePhoto? frontPhoto, CapturePhoto? sidePhoto, double? heightCm, MeasureUnit unit, bool heightInvalid, double? weightKg, CaptureNotice? notice, MeasurementSession? session, MeasurementTemplate? template, String? qcFailCode, CapturePose? qcFailPose, String? qcFailMessage, CaptureProblem? problem, String? problemMessage, bool safetyStarting, bool saving, bool saved
});


$CapturePhotoCopyWith<$Res>? get frontPhoto;$CapturePhotoCopyWith<$Res>? get sidePhoto;$MeasurementSessionCopyWith<$Res>? get session;

}
/// @nodoc
class _$CaptureStateCopyWithImpl<$Res>
    implements $CaptureStateCopyWith<$Res> {
  _$CaptureStateCopyWithImpl(this._self, this._then);

  final CaptureState _self;
  final $Res Function(CaptureState) _then;

/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? step = null,Object? pose = null,Object? cameraReady = null,Object? awaitingLight = null,Object? facing = null,Object? canFlip = null,Object? autoTimer = null,Object? tooDark = null,Object? countdown = freezed,Object? frontPhoto = freezed,Object? sidePhoto = freezed,Object? heightCm = freezed,Object? unit = null,Object? heightInvalid = null,Object? weightKg = freezed,Object? notice = freezed,Object? session = freezed,Object? template = freezed,Object? qcFailCode = freezed,Object? qcFailPose = freezed,Object? qcFailMessage = freezed,Object? problem = freezed,Object? problemMessage = freezed,Object? safetyStarting = null,Object? saving = null,Object? saved = null,}) {
  return _then(CaptureState(
step: null == step ? _self.step : step // ignore: cast_nullable_to_non_nullable
as CaptureStep,pose: null == pose ? _self.pose : pose // ignore: cast_nullable_to_non_nullable
as CapturePose,cameraReady: null == cameraReady ? _self.cameraReady : cameraReady // ignore: cast_nullable_to_non_nullable
as bool,awaitingLight: null == awaitingLight ? _self.awaitingLight : awaitingLight // ignore: cast_nullable_to_non_nullable
as bool,facing: null == facing ? _self.facing : facing // ignore: cast_nullable_to_non_nullable
as CameraFacing,canFlip: null == canFlip ? _self.canFlip : canFlip // ignore: cast_nullable_to_non_nullable
as bool,autoTimer: null == autoTimer ? _self.autoTimer : autoTimer // ignore: cast_nullable_to_non_nullable
as bool,tooDark: null == tooDark ? _self.tooDark : tooDark // ignore: cast_nullable_to_non_nullable
as bool,countdown: freezed == countdown ? _self.countdown : countdown // ignore: cast_nullable_to_non_nullable
as CountdownCount?,frontPhoto: freezed == frontPhoto ? _self.frontPhoto : frontPhoto // ignore: cast_nullable_to_non_nullable
as CapturePhoto?,sidePhoto: freezed == sidePhoto ? _self.sidePhoto : sidePhoto // ignore: cast_nullable_to_non_nullable
as CapturePhoto?,heightCm: freezed == heightCm ? _self.heightCm : heightCm // ignore: cast_nullable_to_non_nullable
as double?,unit: null == unit ? _self.unit : unit // ignore: cast_nullable_to_non_nullable
as MeasureUnit,heightInvalid: null == heightInvalid ? _self.heightInvalid : heightInvalid // ignore: cast_nullable_to_non_nullable
as bool,weightKg: freezed == weightKg ? _self.weightKg : weightKg // ignore: cast_nullable_to_non_nullable
as double?,notice: freezed == notice ? _self.notice : notice // ignore: cast_nullable_to_non_nullable
as CaptureNotice?,session: freezed == session ? _self.session : session // ignore: cast_nullable_to_non_nullable
as MeasurementSession?,template: freezed == template ? _self.template : template // ignore: cast_nullable_to_non_nullable
as MeasurementTemplate?,qcFailCode: freezed == qcFailCode ? _self.qcFailCode : qcFailCode // ignore: cast_nullable_to_non_nullable
as String?,qcFailPose: freezed == qcFailPose ? _self.qcFailPose : qcFailPose // ignore: cast_nullable_to_non_nullable
as CapturePose?,qcFailMessage: freezed == qcFailMessage ? _self.qcFailMessage : qcFailMessage // ignore: cast_nullable_to_non_nullable
as String?,problem: freezed == problem ? _self.problem : problem // ignore: cast_nullable_to_non_nullable
as CaptureProblem?,problemMessage: freezed == problemMessage ? _self.problemMessage : problemMessage // ignore: cast_nullable_to_non_nullable
as String?,safetyStarting: null == safetyStarting ? _self.safetyStarting : safetyStarting // ignore: cast_nullable_to_non_nullable
as bool,saving: null == saving ? _self.saving : saving // ignore: cast_nullable_to_non_nullable
as bool,saved: null == saved ? _self.saved : saved // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}
/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$CapturePhotoCopyWith<$Res>? get frontPhoto {
    if (_self.frontPhoto == null) {
    return null;
  }

  return $CapturePhotoCopyWith<$Res>(_self.frontPhoto!, (value) {
    return _then(_self.copyWith(frontPhoto: value));
  });
}/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$CapturePhotoCopyWith<$Res>? get sidePhoto {
    if (_self.sidePhoto == null) {
    return null;
  }

  return $CapturePhotoCopyWith<$Res>(_self.sidePhoto!, (value) {
    return _then(_self.copyWith(sidePhoto: value));
  });
}/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$MeasurementSessionCopyWith<$Res>? get session {
    if (_self.session == null) {
    return null;
  }

  return $MeasurementSessionCopyWith<$Res>(_self.session!, (value) {
    return _then(_self.copyWith(session: value));
  });
}
}


/// Adds pattern-matching-related methods to [CaptureState].
extension CaptureStatePatterns on CaptureState {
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

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _CaptureState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _CaptureState() when $default != null:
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

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _CaptureState value)  $default,){
final _that = this;
switch (_that) {
case _CaptureState():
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

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _CaptureState value)?  $default,){
final _that = this;
switch (_that) {
case _CaptureState() when $default != null:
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

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( CaptureStep step,  CapturePose pose,  bool cameraReady,  bool awaitingLight,  CameraFacing facing,  bool canFlip,  bool autoTimer,  bool tooDark,  CountdownCount? countdown,  CapturePhoto? frontPhoto,  CapturePhoto? sidePhoto,  double? heightCm,  MeasureUnit unit,  bool heightInvalid,  double? weightKg,  CaptureNotice? notice,  MeasurementSession? session,  MeasurementTemplate? template,  String? qcFailCode,  CapturePose? qcFailPose,  String? qcFailMessage,  CaptureProblem? problem,  String? problemMessage,  bool safetyStarting,  bool saving,  bool saved)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _CaptureState() when $default != null:
return $default(_that.step,_that.pose,_that.cameraReady,_that.awaitingLight,_that.facing,_that.canFlip,_that.autoTimer,_that.tooDark,_that.countdown,_that.frontPhoto,_that.sidePhoto,_that.heightCm,_that.unit,_that.heightInvalid,_that.weightKg,_that.notice,_that.session,_that.template,_that.qcFailCode,_that.qcFailPose,_that.qcFailMessage,_that.problem,_that.problemMessage,_that.safetyStarting,_that.saving,_that.saved);case _:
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

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( CaptureStep step,  CapturePose pose,  bool cameraReady,  bool awaitingLight,  CameraFacing facing,  bool canFlip,  bool autoTimer,  bool tooDark,  CountdownCount? countdown,  CapturePhoto? frontPhoto,  CapturePhoto? sidePhoto,  double? heightCm,  MeasureUnit unit,  bool heightInvalid,  double? weightKg,  CaptureNotice? notice,  MeasurementSession? session,  MeasurementTemplate? template,  String? qcFailCode,  CapturePose? qcFailPose,  String? qcFailMessage,  CaptureProblem? problem,  String? problemMessage,  bool safetyStarting,  bool saving,  bool saved)  $default,) {final _that = this;
switch (_that) {
case _CaptureState():
return $default(_that.step,_that.pose,_that.cameraReady,_that.awaitingLight,_that.facing,_that.canFlip,_that.autoTimer,_that.tooDark,_that.countdown,_that.frontPhoto,_that.sidePhoto,_that.heightCm,_that.unit,_that.heightInvalid,_that.weightKg,_that.notice,_that.session,_that.template,_that.qcFailCode,_that.qcFailPose,_that.qcFailMessage,_that.problem,_that.problemMessage,_that.safetyStarting,_that.saving,_that.saved);case _:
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

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( CaptureStep step,  CapturePose pose,  bool cameraReady,  bool awaitingLight,  CameraFacing facing,  bool canFlip,  bool autoTimer,  bool tooDark,  CountdownCount? countdown,  CapturePhoto? frontPhoto,  CapturePhoto? sidePhoto,  double? heightCm,  MeasureUnit unit,  bool heightInvalid,  double? weightKg,  CaptureNotice? notice,  MeasurementSession? session,  MeasurementTemplate? template,  String? qcFailCode,  CapturePose? qcFailPose,  String? qcFailMessage,  CaptureProblem? problem,  String? problemMessage,  bool safetyStarting,  bool saving,  bool saved)?  $default,) {final _that = this;
switch (_that) {
case _CaptureState() when $default != null:
return $default(_that.step,_that.pose,_that.cameraReady,_that.awaitingLight,_that.facing,_that.canFlip,_that.autoTimer,_that.tooDark,_that.countdown,_that.frontPhoto,_that.sidePhoto,_that.heightCm,_that.unit,_that.heightInvalid,_that.weightKg,_that.notice,_that.session,_that.template,_that.qcFailCode,_that.qcFailPose,_that.qcFailMessage,_that.problem,_that.problemMessage,_that.safetyStarting,_that.saving,_that.saved);case _:
  return null;

}
}

}

/// @nodoc


class _CaptureState extends CaptureState {
  const _CaptureState({this.step = CaptureStep.camera, this.pose = CapturePose.front, this.cameraReady = false, this.awaitingLight = false, this.facing = CameraFacing.back, this.canFlip = false, this.autoTimer = false, this.tooDark = false, this.countdown, this.frontPhoto, this.sidePhoto, this.heightCm, this.unit = MeasureUnit.inch, this.heightInvalid = false, this.weightKg, this.notice, this.session, this.template, this.qcFailCode, this.qcFailPose, this.qcFailMessage, this.problem, this.problemMessage, this.safetyStarting = false, this.saving = false, this.saved = false}): super._();
  

@override@JsonKey() final  CaptureStep step;
/// The pose the viewfinder is capturing ("Pose 1 of 2"/"Pose 2 of 2"
/// over-media bar title, M-9).
@override@JsonKey() final  CapturePose pose;
/// The camera acquired and previewing.
@override@JsonKey() final  bool cameraReady;
/// A hardware camera is open but has not read a frame yet: the view is
/// neither ready nor timed until its first light reading, so a camera that
/// shows nothing is never called ready.
@override@JsonKey() final  bool awaitingLight;
/// The lens in use and whether the device has another to switch to.
@override@JsonKey() final  CameraFacing facing;
@override@JsonKey() final  bool canFlip;
/// The Timer chip: off (default, Figma) only the shutter captures; on, the
/// viewfinder arms the 3-2-1 by itself after the searching beat.
@override@JsonKey() final  bool autoTimer;
/// The view is too dark to measure: the shutter and the timer wait for
/// better light.
@override@JsonKey() final  bool tooDark;
/// Non-null while the 3-2-1 runs (MI-12).
@override final  CountdownCount? countdown;
/// Accepted frames — a pose-2 QC failure keeps [frontPhoto] (M-10:
/// an accepted pose is never discarded; the retake resubmits it
/// with the fresh side frame).
@override final  CapturePhoto? frontPhoto;
@override final  CapturePhoto? sidePhoto;
/// Height is canonical cm; how it is entered and read is the account's
/// height unit (C68). Pre-filled from the newest session — when on file,
/// the height step is skipped (flows/vault.md §1). [unit] is the
/// measurements list's unit.
@override final  double? heightCm;
@override@JsonKey() final  MeasureUnit unit;
@override@JsonKey() final  bool heightInvalid;
/// R38: the optional weight beside the height, canonical kg; null when
/// left empty (the result then says it is less accurate).
@override final  double? weightKg;
/// Set when a submit came back to the height step without a result.
@override final  CaptureNotice? notice;
/// The `pending_save` result (results step).
@override final  MeasurementSession? session;
/// The field set [session] was measured with; the results switch re-reads
/// the photos with the other one.
@override final  MeasurementTemplate? template;
/// First-failure-only QC wire code + its failing pose (qc-fail step).
@override final  String? qcFailCode;
@override final  CapturePose? qcFailPose;
/// The gateway's sentence for a refusal it answers before QC.
@override final  String? qcFailMessage;
/// Why the photos were not measured (unavailable step), and the API's
/// sentence where the state shows it as given.
@override final  CaptureProblem? problem;
@override final  String? problemMessage;
/// The safety check is starting after a quiet spell; the processing step
/// says so while the photos are sent again.
@override@JsonKey() final  bool safetyStarting;
@override@JsonKey() final  bool saving;
/// Save landed — the screen routes to the vault (C7).
@override@JsonKey() final  bool saved;

/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$CaptureStateCopyWith<_CaptureState> get copyWith => __$CaptureStateCopyWithImpl<_CaptureState>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _CaptureState&&(identical(other.step, step) || other.step == step)&&(identical(other.pose, pose) || other.pose == pose)&&(identical(other.cameraReady, cameraReady) || other.cameraReady == cameraReady)&&(identical(other.awaitingLight, awaitingLight) || other.awaitingLight == awaitingLight)&&(identical(other.facing, facing) || other.facing == facing)&&(identical(other.canFlip, canFlip) || other.canFlip == canFlip)&&(identical(other.autoTimer, autoTimer) || other.autoTimer == autoTimer)&&(identical(other.tooDark, tooDark) || other.tooDark == tooDark)&&(identical(other.countdown, countdown) || other.countdown == countdown)&&(identical(other.frontPhoto, frontPhoto) || other.frontPhoto == frontPhoto)&&(identical(other.sidePhoto, sidePhoto) || other.sidePhoto == sidePhoto)&&(identical(other.heightCm, heightCm) || other.heightCm == heightCm)&&(identical(other.unit, unit) || other.unit == unit)&&(identical(other.heightInvalid, heightInvalid) || other.heightInvalid == heightInvalid)&&(identical(other.weightKg, weightKg) || other.weightKg == weightKg)&&(identical(other.notice, notice) || other.notice == notice)&&(identical(other.session, session) || other.session == session)&&(identical(other.template, template) || other.template == template)&&(identical(other.qcFailCode, qcFailCode) || other.qcFailCode == qcFailCode)&&(identical(other.qcFailPose, qcFailPose) || other.qcFailPose == qcFailPose)&&(identical(other.qcFailMessage, qcFailMessage) || other.qcFailMessage == qcFailMessage)&&(identical(other.problem, problem) || other.problem == problem)&&(identical(other.problemMessage, problemMessage) || other.problemMessage == problemMessage)&&(identical(other.safetyStarting, safetyStarting) || other.safetyStarting == safetyStarting)&&(identical(other.saving, saving) || other.saving == saving)&&(identical(other.saved, saved) || other.saved == saved));
}


@override
int get hashCode => Object.hashAll([runtimeType,step,pose,cameraReady,awaitingLight,facing,canFlip,autoTimer,tooDark,countdown,frontPhoto,sidePhoto,heightCm,unit,heightInvalid,weightKg,notice,session,template,qcFailCode,qcFailPose,qcFailMessage,problem,problemMessage,safetyStarting,saving,saved]);

@override
String toString() {
  return 'CaptureState(step: $step, pose: $pose, cameraReady: $cameraReady, awaitingLight: $awaitingLight, facing: $facing, canFlip: $canFlip, autoTimer: $autoTimer, tooDark: $tooDark, countdown: $countdown, frontPhoto: $frontPhoto, sidePhoto: $sidePhoto, heightCm: $heightCm, unit: $unit, heightInvalid: $heightInvalid, weightKg: $weightKg, notice: $notice, session: $session, template: $template, qcFailCode: $qcFailCode, qcFailPose: $qcFailPose, qcFailMessage: $qcFailMessage, problem: $problem, problemMessage: $problemMessage, safetyStarting: $safetyStarting, saving: $saving, saved: $saved)';
}


}

/// @nodoc
abstract mixin class _$CaptureStateCopyWith<$Res> implements $CaptureStateCopyWith<$Res> {
  factory _$CaptureStateCopyWith(_CaptureState value, $Res Function(_CaptureState) _then) = __$CaptureStateCopyWithImpl;
@override @useResult
$Res call({
 CaptureStep step, CapturePose pose, bool cameraReady, bool awaitingLight, CameraFacing facing, bool canFlip, bool autoTimer, bool tooDark, CountdownCount? countdown, CapturePhoto? frontPhoto, CapturePhoto? sidePhoto, double? heightCm, MeasureUnit unit, bool heightInvalid, double? weightKg, CaptureNotice? notice, MeasurementSession? session, MeasurementTemplate? template, String? qcFailCode, CapturePose? qcFailPose, String? qcFailMessage, CaptureProblem? problem, String? problemMessage, bool safetyStarting, bool saving, bool saved
});


@override $CapturePhotoCopyWith<$Res>? get frontPhoto;@override $CapturePhotoCopyWith<$Res>? get sidePhoto;@override $MeasurementSessionCopyWith<$Res>? get session;

}
/// @nodoc
class __$CaptureStateCopyWithImpl<$Res>
    implements _$CaptureStateCopyWith<$Res> {
  __$CaptureStateCopyWithImpl(this._self, this._then);

  final _CaptureState _self;
  final $Res Function(_CaptureState) _then;

/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? step = null,Object? pose = null,Object? cameraReady = null,Object? awaitingLight = null,Object? facing = null,Object? canFlip = null,Object? autoTimer = null,Object? tooDark = null,Object? countdown = freezed,Object? frontPhoto = freezed,Object? sidePhoto = freezed,Object? heightCm = freezed,Object? unit = null,Object? heightInvalid = null,Object? weightKg = freezed,Object? notice = freezed,Object? session = freezed,Object? template = freezed,Object? qcFailCode = freezed,Object? qcFailPose = freezed,Object? qcFailMessage = freezed,Object? problem = freezed,Object? problemMessage = freezed,Object? safetyStarting = null,Object? saving = null,Object? saved = null,}) {
  return _then(_CaptureState(
step: null == step ? _self.step : step // ignore: cast_nullable_to_non_nullable
as CaptureStep,pose: null == pose ? _self.pose : pose // ignore: cast_nullable_to_non_nullable
as CapturePose,cameraReady: null == cameraReady ? _self.cameraReady : cameraReady // ignore: cast_nullable_to_non_nullable
as bool,awaitingLight: null == awaitingLight ? _self.awaitingLight : awaitingLight // ignore: cast_nullable_to_non_nullable
as bool,facing: null == facing ? _self.facing : facing // ignore: cast_nullable_to_non_nullable
as CameraFacing,canFlip: null == canFlip ? _self.canFlip : canFlip // ignore: cast_nullable_to_non_nullable
as bool,autoTimer: null == autoTimer ? _self.autoTimer : autoTimer // ignore: cast_nullable_to_non_nullable
as bool,tooDark: null == tooDark ? _self.tooDark : tooDark // ignore: cast_nullable_to_non_nullable
as bool,countdown: freezed == countdown ? _self.countdown : countdown // ignore: cast_nullable_to_non_nullable
as CountdownCount?,frontPhoto: freezed == frontPhoto ? _self.frontPhoto : frontPhoto // ignore: cast_nullable_to_non_nullable
as CapturePhoto?,sidePhoto: freezed == sidePhoto ? _self.sidePhoto : sidePhoto // ignore: cast_nullable_to_non_nullable
as CapturePhoto?,heightCm: freezed == heightCm ? _self.heightCm : heightCm // ignore: cast_nullable_to_non_nullable
as double?,unit: null == unit ? _self.unit : unit // ignore: cast_nullable_to_non_nullable
as MeasureUnit,heightInvalid: null == heightInvalid ? _self.heightInvalid : heightInvalid // ignore: cast_nullable_to_non_nullable
as bool,weightKg: freezed == weightKg ? _self.weightKg : weightKg // ignore: cast_nullable_to_non_nullable
as double?,notice: freezed == notice ? _self.notice : notice // ignore: cast_nullable_to_non_nullable
as CaptureNotice?,session: freezed == session ? _self.session : session // ignore: cast_nullable_to_non_nullable
as MeasurementSession?,template: freezed == template ? _self.template : template // ignore: cast_nullable_to_non_nullable
as MeasurementTemplate?,qcFailCode: freezed == qcFailCode ? _self.qcFailCode : qcFailCode // ignore: cast_nullable_to_non_nullable
as String?,qcFailPose: freezed == qcFailPose ? _self.qcFailPose : qcFailPose // ignore: cast_nullable_to_non_nullable
as CapturePose?,qcFailMessage: freezed == qcFailMessage ? _self.qcFailMessage : qcFailMessage // ignore: cast_nullable_to_non_nullable
as String?,problem: freezed == problem ? _self.problem : problem // ignore: cast_nullable_to_non_nullable
as CaptureProblem?,problemMessage: freezed == problemMessage ? _self.problemMessage : problemMessage // ignore: cast_nullable_to_non_nullable
as String?,safetyStarting: null == safetyStarting ? _self.safetyStarting : safetyStarting // ignore: cast_nullable_to_non_nullable
as bool,saving: null == saving ? _self.saving : saving // ignore: cast_nullable_to_non_nullable
as bool,saved: null == saved ? _self.saved : saved // ignore: cast_nullable_to_non_nullable
as bool,
  ));
}

/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$CapturePhotoCopyWith<$Res>? get frontPhoto {
    if (_self.frontPhoto == null) {
    return null;
  }

  return $CapturePhotoCopyWith<$Res>(_self.frontPhoto!, (value) {
    return _then(_self.copyWith(frontPhoto: value));
  });
}/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$CapturePhotoCopyWith<$Res>? get sidePhoto {
    if (_self.sidePhoto == null) {
    return null;
  }

  return $CapturePhotoCopyWith<$Res>(_self.sidePhoto!, (value) {
    return _then(_self.copyWith(sidePhoto: value));
  });
}/// Create a copy of CaptureState
/// with the given fields replaced by the non-null parameter values.
@override
@pragma('vm:prefer-inline')
$MeasurementSessionCopyWith<$Res>? get session {
    if (_self.session == null) {
    return null;
  }

  return $MeasurementSessionCopyWith<$Res>(_self.session!, (value) {
    return _then(_self.copyWith(session: value));
  });
}
}

// dart format on
