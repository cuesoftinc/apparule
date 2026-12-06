import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// An asset bundle that serves the dev seed JSON from disk with a test's
/// edits applied (read synchronously: file futures never complete under a
/// widget test's fake clock): [edits] maps an asset path to a function that
/// changes the decoded seed. Any other asset is missing, as in a production
/// bundle.
class SeedOverrideBundle extends CachingAssetBundle {
  SeedOverrideBundle(this.edits);

  final Map<String, void Function(Map<String, dynamic> seed)> edits;

  @override
  Future<ByteData> load(String key) async {
    final edit = edits[key];
    if (edit == null) throw FlutterError('Unable to load asset: $key');
    final seed =
        jsonDecode(File(key).readAsStringSync()) as Map<String, dynamic>;
    edit(seed);
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(seed)));
    return ByteData.sublistView(bytes);
  }
}
