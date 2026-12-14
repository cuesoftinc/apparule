import 'package:apparule/src/core/public_origin.dart';

/// The one support destination of Apparule: the web's support page on the
/// live host, the same address both store listings give (web/src/lib/support.ts).
const String kSupportUrl = '$kPublicOrigin/support';

/// The Apparule privacy notice and terms: Apparule's own pages, never the
/// group policy index (web/src/lib/support.ts PRIVACY_NOTICE_URL, TERMS_URL).
const String kPrivacyUrl = 'https://privacy.cuesoft.io/apparule/';
const String kTermsUrl = 'https://terms.cuesoft.io/apparule/';

/// The public account deletion page at its What Is Kept list, which the
/// Delete Account screen opens (web/src/lib/support.ts APP_DELETE_ACCOUNT_URL,
/// account-deletion.ts KEPT_ANCHOR).
const String kDeleteAccountKeptUrl =
    '$kPublicOrigin/delete-account#kept-heading';
