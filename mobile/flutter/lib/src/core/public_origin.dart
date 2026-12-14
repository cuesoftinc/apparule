/// The public host of Apparule: every link the app shows or shares names it,
/// and the web, the API and this app agree on it (scripts/check-public-host.py
/// fails the build on any other host in a user-facing string).
const String kPublicHost = 'apparule.com';

/// [kPublicHost] as an origin, the base of every public link.
const String kPublicOrigin = 'https://$kPublicHost';
