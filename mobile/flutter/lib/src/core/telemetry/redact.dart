/// Query parameters whose values open something on their own: a share
/// `token`, and the signature of a signed file link (Google Cloud Storage
/// `X-Goog-Signature` with its `X-Goog-Credential`, and `Signature` as on
/// signed CDN video links). Matched without case.
const _secretQueryKeys = {
  'token',
  'signature',
  'x-goog-signature',
  'x-goog-credential',
};

/// A URL with the value of every secret query parameter (_secretQueryKeys)
/// replaced by `redacted`, as the web's RUM does (observability-react
/// 2.25.3); the other parameters stay, so the link still says what it was.
String redactTokenQuery(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasQuery) return url;
  final pairs = uri.query
      .split('&')
      .map((pair) {
        final at = pair.indexOf('=');
        final key = at < 0 ? pair : pair.substring(0, at);
        return _secretQueryKeys.contains(
              Uri.decodeQueryComponent(key).toLowerCase(),
            )
            ? '$key=redacted'
            : pair;
      })
      .join('&');
  return uri.replace(query: pairs).toString();
}
