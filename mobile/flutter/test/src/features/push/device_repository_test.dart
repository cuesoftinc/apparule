import 'dart:convert';

import 'package:apparule/src/features/push/data/device_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/recording_dio.dart';

void main() {
  test('register posts the token and the platform in the body', () async {
    final rig = RecordingDio((o, b) => jsonReply(204, <String, Object?>{}));

    await DeviceRepositoryApi(dio: rig.dio).register('tok-1', platform: 'ios');

    final request = rig.requests.single;
    expect(request.options.method, 'POST');
    expect(request.options.path, '/api/v1/me/devices');
    expect(jsonDecode(request.body), <String, Object?>{
      'token': 'tok-1',
      'platform': 'ios',
    });
  });

  test(
    'unregister deletes with the token in the body, never the path',
    () async {
      final rig = RecordingDio((o, b) => jsonReply(204, <String, Object?>{}));

      await DeviceRepositoryApi(dio: rig.dio).unregister('tok-1');

      final request = rig.requests.single;
      expect(request.options.method, 'DELETE');
      expect(request.options.path, '/api/v1/me/devices');
      expect(jsonDecode(request.body), <String, Object?>{'token': 'tok-1'});
    },
  );
}
