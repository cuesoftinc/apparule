/// A URL with the value of every `token` query parameter replaced by
/// `redacted`, as the web's RUM does; the other parameters stay.
String redactTokenQuery(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasQuery) return url;
  final pairs = uri.query
      .split('&')
      .map((pair) {
        final at = pair.indexOf('=');
        final key = at < 0 ? pair : pair.substring(0, at);
        return Uri.decodeQueryComponent(key).toLowerCase() == 'token'
            ? '$key=redacted'
            : pair;
      })
      .join('&');
  return uri.replace(query: pairs).toString();
}
