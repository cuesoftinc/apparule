/// The age choices the age step offers (R31: Apparule is 13+, with a
/// parent's agreement under 18; no date of birth is ever asked).
enum AgeBand {
  /// 18 or older: agrees to the terms for themselves.
  adult,

  /// 13 to 17: a parent or guardian must agree first.
  teen,

  /// Under 13: refused, and nothing is stored.
  under13,
}
