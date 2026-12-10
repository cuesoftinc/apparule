import 'package:apparule/src/core/sample/sample_people.dart';

/// Which account the TEST_MODE phone shows: the shopper (default), the
/// designer, or an account carrying one role: organiser, model, press, buyer
/// or staff, so every role's screens can be opened on a device.
enum ViewerPersona {
  shopper('temi.adeyemi'),
  designer('maisonadaora'),
  organiser('temi.adeyemi'),
  model('ines.benali'),
  press('chloe.mr'),
  buyer('akosua.b'),
  staff('obi.nnamdi');

  const ViewerPersona(this.username);

  final String username;

  SamplePerson get person => sampleOf(username);
  bool get isDesigner => this == designer;
  bool get isStaff => this == staff;

  /// The account roles the persona starts with.
  Set<String> get roles => switch (this) {
    organiser => const <String>{'organiser'},
    model => const <String>{'model'},
    press => const <String>{'press'},
    buyer => const <String>{'buyer'},
    _ => const <String>{},
  };

  /// The persona named by the `SAMPLE_VIEWER` define.
  static ViewerPersona parse(String value) => values.firstWhere(
    (persona) => persona.name == value,
    orElse: () => shopper,
  );
}
