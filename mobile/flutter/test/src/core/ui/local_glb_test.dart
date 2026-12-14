import 'dart:io';

import 'package:apparule/src/core/ui/local_glb.dart';
import 'package:flutter_test/flutter_test.dart';

/// The 3D viewer is handed a glb on the phone, never a remote URL the web
/// view would fetch across origins (the storage bucket refuses it).
void main() {
  late HttpServer server;
  late int asks;
  late Directory dir;

  // flutter_test answers every HttpClient with a stand-in; this test talks
  // to a real server on the loopback.
  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    asks = 0;
    localGlbDirectory = dir = Directory.systemTemp.createTempSync('glb-test');
    server = (await HttpServer.bind(InternetAddress.loopbackIPv4, 0))
      ..listen((request) async {
        asks++;
        final response = request.response;
        if (request.uri.path.endsWith('denied.glb')) {
          response.statusCode = HttpStatus.forbidden;
        } else {
          response.add(<int>[0x67, 0x6c, 0x54, 0x46]);
        }
        await response.close();
      });
  });

  tearDown(() async {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  String url(String path, [String query = '']) =>
      'http://${server.address.address}:${server.port}$path$query';

  test('a remote glb lands on the phone as a file URI', () async {
    final local = await localGlbSource(url('/b/k1.glb', '?X-Goog-Signature=a'));
    final uri = Uri.parse(local);
    expect(uri.isScheme('file'), isTrue);
    expect(File(uri.toFilePath()).readAsBytesSync(), <int>[
      0x67,
      0x6c,
      0x54,
      0x46,
    ]);
  });

  test('a link signed again finds the copy already on the phone', () async {
    final first = await localGlbSource(url('/b/k2.glb', '?sig=1'));
    final second = await localGlbSource(url('/b/k2.glb', '?sig=2'));
    expect(second, first);
    expect(asks, 1);
  });

  test('a refused glb is an error, never a file', () async {
    await expectLater(
      localGlbSource(url('/b/denied.glb')),
      throwsA(isA<HttpException>()),
    );
    expect(dir.listSync().whereType<File>(), isEmpty);
  });

  test('an asset or a file URI is used as it is', () async {
    expect(await localGlbSource('assets/body.glb'), 'assets/body.glb');
    expect(await localGlbSource('file:///x/body.glb'), 'file:///x/body.glb');
    expect(asks, 0);
  });
}
