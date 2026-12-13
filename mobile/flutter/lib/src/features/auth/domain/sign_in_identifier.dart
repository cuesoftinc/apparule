import 'package:apparule/src/features/auth/domain/dial_codes.dart';

/// What the one sign-in field holds so far.
enum IdentifierKind { empty, email, phone, unknown }

/// Why a typed value cannot be sent: nothing usable, a broken email, or a
/// number without a country code the app can resolve.
enum IdentifierProblem { enter, email, phone }

/// A value the code goes to: the email as typed, or a phone number as E.164.
class ResolvedIdentifier {
  const ResolvedIdentifier.ok(this.kind, this.value) : problem = null;
  const ResolvedIdentifier.refused(this.problem) : kind = null, value = null;

  final IdentifierKind? kind;
  final String? value;
  final IdentifierProblem? problem;

  bool get ok => problem == null;
  bool get isPhone => kind == IdentifierKind.phone;
}

final RegExp _emailShape = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final RegExp _phoneChars = RegExp(r'^[+\d\s().-]+$');
final RegExp _nonDigit = RegExp(r'\D');

/// An "@" means email; digits and number punctuation with 7 or more digits
/// mean phone.
IdentifierKind identifierKind(String value) {
  final v = value.trim();
  if (v.isEmpty) return IdentifierKind.empty;
  if (v.contains('@')) return IdentifierKind.email;
  if (_phoneChars.hasMatch(v) && v.replaceAll(_nonDigit, '').length >= 7) {
    return IdentifierKind.phone;
  }
  return IdentifierKind.unknown;
}

/// The address a code goes to. [region] is the device's ISO region (null when
/// unknown) and decides the country of a number written the local way;
/// [phoneEnabled] is whether the server texts codes.
ResolvedIdentifier resolveIdentifier(
  String value, {
  required String? region,
  required bool phoneEnabled,
}) {
  final v = value.trim();
  switch (identifierKind(v)) {
    case IdentifierKind.empty:
    case IdentifierKind.unknown:
      return const ResolvedIdentifier.refused(IdentifierProblem.enter);
    case IdentifierKind.email:
      return v.length <= 254 && _emailShape.hasMatch(v)
          ? ResolvedIdentifier.ok(IdentifierKind.email, v)
          : const ResolvedIdentifier.refused(IdentifierProblem.email);
    case IdentifierKind.phone:
      if (!phoneEnabled) {
        return const ResolvedIdentifier.refused(IdentifierProblem.email);
      }
      final e164 = _toE164(v, region);
      return e164 == null
          ? const ResolvedIdentifier.refused(IdentifierProblem.phone)
          : ResolvedIdentifier.ok(IdentifierKind.phone, e164);
  }
}

/// E.164 ("+2348012345678"), or null when the number cannot be placed: no
/// plus and no known region, or more digits than E.164 allows.
String? _toE164(String value, String? region) {
  final digits = value.replaceAll(_nonDigit, '');
  String e164;
  if (value.startsWith('+')) {
    e164 = '+$digits';
  } else if (value.startsWith('00')) {
    e164 = '+${digits.substring(2)}';
  } else {
    final upper = region?.toUpperCase();
    final code = upper == null ? null : kDialCodes[upper];
    if (code == null) return null;
    var national = digits;
    if (code == '1') {
      if (national.length == 11 && national.startsWith('1')) {
        national = national.substring(1);
      }
    } else if (national.startsWith('0') && !kKeepsLeadingZero.contains(upper)) {
      national = national.substring(1);
    }
    e164 = '+$code$national';
  }
  return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(e164) ? e164 : null;
}
