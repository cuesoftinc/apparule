/// The body the 3D models show (R118): Woman, Man or the Unisex body, which is
/// what an account that never chose has. The wire names are the API's
/// `body_choice` values.
enum BodyChoice {
  women,
  men,
  neutral;

  /// The choice an API value names; Unisex for anything else.
  static BodyChoice fromWire(Object? value) => switch (value) {
    'women' => BodyChoice.women,
    'men' => BodyChoice.men,
    _ => BodyChoice.neutral,
  };
}
