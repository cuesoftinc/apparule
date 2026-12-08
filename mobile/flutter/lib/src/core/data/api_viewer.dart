import 'package:apparule/src/core/data/api_json.dart';
import 'package:dio/dio.dart';

/// The signed-in account as `GET /me` returns it: who owns "my" content, the
/// shell's avatar and name, and what the account may post or host.
class SignedInViewer extends AccountRef {
  const SignedInViewer({
    required super.id,
    required super.username,
    required super.displayName,
    super.avatarUrl,
    super.isDesigner,
    this.isAdult = false,
    this.isStaff = false,
    this.country = '',
  });

  factory SignedInViewer.fromMe(Map<String, dynamic> json) => SignedInViewer(
    id: json['id'] as String,
    username: json['username'] as String,
    displayName: json['display_name'] as String? ?? json['username'] as String,
    avatarUrl: json['avatar_url'] as String?,
    isDesigner: mapOf(json['designer'])['enabled'] as bool? ?? false,
    isAdult: json['age_band'] == '18_plus',
    isStaff: json['is_staff'] as bool? ?? false,
    country: mapOf(json['profile_location'])['country'] as String? ?? '',
  );

  /// The account's age band is `18_plus`; an account with no band is held to
  /// the under-18 rules (D72).
  final bool isAdult;

  /// A staff account (`is_staff`).
  final bool isStaff;

  /// The account's own country (ISO 3166) from its profile location; empty
  /// when the profile has none.
  final String country;

  /// A story may go to Everyone: a designer account aged 18 and over
  /// (stories.go, no staff exception).
  bool get canPostToEveryone => isDesigner && isAdult;

  /// Go Live opens: a designer account aged 18 and over, or a staff designer
  /// of any band (live.go checkLiveHost).
  bool get canHostLive => isDesigner && (isAdult || isStaff);

  /// The advertiser routes open: a designer account aged 18 and over
  /// (ads.go adsEligible, no staff exception).
  bool get canAdvertise => isDesigner && isAdult;

  /// Events open to the account: a designer or staff (events.go
  /// eventStaffOrDesigner).
  bool get canHostEvents => isDesigner || isStaff;

  /// An event the account creates may set a venue: its host designer is 18
  /// and over, or the account hosts as staff with no designer profile
  /// (events.go checkEventWrite).
  bool get canSetEventVenue => canHostEvents && (!isDesigner || isAdult);

  /// Whether [username] names this account.
  bool owns(String username) =>
      this.username.isNotEmpty && this.username == username;
}

/// Reads `GET /me` once per session and keeps it until [forget].
class ApiViewer {
  ApiViewer(this._dio);

  final Dio _dio;
  Future<SignedInViewer>? _me;

  Future<SignedInViewer> me() => _me ??= _load();

  /// Drops the cached account so the next [me] reads `/me` again.
  void forget() => _me = null;

  Future<SignedInViewer> _load() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>('/api/v1/me');
      return SignedInViewer.fromMe(response.data!);
    } on Object {
      _me = null;
      rethrow;
    }
  }
}
