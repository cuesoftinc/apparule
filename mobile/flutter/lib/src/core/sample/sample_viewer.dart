import 'package:apparule/src/core/sample/sample_people.dart';

/// Which side of the app the phone shows: the shopper (default) or the
/// designer, so designer-only screens (Create Reel, Go Live, Event Create,
/// Ads Manager) can be opened on a device.
enum ViewerPersona {
  shopper('kiki.adeyemi'),
  designer('amara.designs');

  const ViewerPersona(this.username);

  final String username;

  SamplePerson get person => sampleOf(username);
  bool get isDesigner => this == designer;

  /// The persona named by the `SAMPLE_VIEWER` define.
  static ViewerPersona parse(String value) =>
      value == 'designer' ? designer : shopper;
}
