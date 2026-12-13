import 'package:flutter_test/flutter_test.dart';

import '../../tool/store/ios_dev_plugins.dart';

const String _dependencies = '''
{"plugins":{"ios":[
  {"name":"camera_avfoundation","dev_dependency":false},
  {"name":"integration_test","dev_dependency":true},
  {"name":"patrol","dev_dependency":true}
],"android":[{"name":"patrol","dev_dependency":true}]}}
''';

const String _package = '''
    dependencies: [
        .package(name: "camera_avfoundation", path: "../.packages/camera_avfoundation-0.11.1"),
        .package(name: "integration_test", path: "../.packages/integration_test"),
        .package(name: "patrol", path: "../.packages/patrol-4.12.0"),
        .package(name: "FlutterFramework", path: "../.packages/FlutterFramework")
    ],
    targets: [
        .target(
            name: "FlutterGeneratedPluginSwiftPackage",
            dependencies: [
                .product(name: "camera-avfoundation", package: "camera_avfoundation"),
                .product(name: "integration-test", package: "integration_test"),
                .product(name: "patrol", package: "patrol"),
                .product(name: "FlutterFramework", package: "FlutterFramework")
            ]
        )
    ]
''';

const String _registrant = '''
#if __has_include(<camera_avfoundation/CameraPlugin.h>)
#import <camera_avfoundation/CameraPlugin.h>
#else
@import camera_avfoundation;
#endif

#if __has_include(<integration_test/IntegrationTestPlugin.h>)
#import <integration_test/IntegrationTestPlugin.h>
#else
@import integration_test;
#endif

#if __has_include(<patrol/PatrolPlugin.h>)
#import <patrol/PatrolPlugin.h>
#else
@import patrol;
#endif

@implementation GeneratedPluginRegistrant

+ (void)registerWithRegistry:(NSObject<FlutterPluginRegistry>*)registry {
  [CameraPlugin registerWithRegistrar:[registry registrarForPlugin:@"CameraPlugin"]];
  [IntegrationTestPlugin registerWithRegistrar:[registry registrarForPlugin:@"IntegrationTestPlugin"]];
  [PatrolPlugin registerWithRegistrar:[registry registrarForPlugin:@"PatrolPlugin"]];
}

@end
''';

/// The store archive drops the iOS dev-dependency plugins Flutter keeps in a
/// release build, and keeps every app plugin.
void main() {
  final dev = iosDevPlugins(_dependencies);

  test('reads the iOS dev dependencies only', () {
    expect(dev, <String>{'integration_test', 'patrol'});
  });

  test('the Swift package keeps app plugins and drops dev ones', () {
    expect(remainingDevPlugins(_package, dev), dev);
    final stripped = stripPackageSwift(_package, dev);
    expect(remainingDevPlugins(stripped, dev), isEmpty);
    expect(stripped, contains('package: "camera_avfoundation")'));
    expect(stripped, contains('.package(name: "FlutterFramework"'));
    expect(
      '\n'.allMatches(_package).length - 4,
      '\n'.allMatches(stripped).length,
    );
  });

  test('the registrant neither imports nor registers dev plugins', () {
    expect(remainingDevPlugins(_registrant, dev), dev);
    final stripped = stripRegistrant(_registrant, dev);
    expect(remainingDevPlugins(stripped, dev), isEmpty);
    expect(stripped, isNot(contains('PatrolPlugin')));
    expect(stripped, isNot(contains('IntegrationTestPlugin')));
    expect(stripped, contains('[CameraPlugin registerWithRegistrar:'));
    expect(stripped, contains('@import camera_avfoundation;\n#endif\n\n@impl'));
  });
}
