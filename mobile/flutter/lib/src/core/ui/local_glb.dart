import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';

/// Turns a glb's address into one the 3D viewer can load.
typedef GlbFetcher = Future<String> Function(String source);

/// The glbs kept on the phone; older ones are deleted as new ones land.
const int kLocalGlbKeep = 8;

final Map<String, Future<String>> _inflight = <String, Future<String>>{};

/// A remote glb downloaded to the phone, as a `file://` URI; any other
/// source (an asset key, a `file://` URI) comes back as it is.
///
/// model_viewer_plus serves model-viewer's page from a loopback server on a
/// random port (`http://127.0.0.1:<port>`, a new port for every viewer) and
/// hands a remote `src` over as a redirect from that page's `/model`.
/// three.js fetches the glb with CORS, the storage bucket allows only the
/// web's origins, so the web view drops the answer and model-viewer reports
/// an error ("The 3D body could not be shown on this device"). No bucket
/// rule can list a random port; downloaded here, outside the web view, the
/// glb is served from the page's own origin.
///
/// The file is named by the URL without its query, so a link signed again
/// for the same glb finds the copy already on the phone.
Future<String> localGlbSource(String source) {
  final uri = Uri.tryParse(source);
  if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
    return Future<String>.value(source);
  }
  final name = '${sha1.convert(utf8.encode('${uri.host}${uri.path}'))}.glb';
  // The block body matters: `remove` returns this very future, and
  // whenComplete would wait for it, so the download would never end.
  return _inflight[name] ??= _download(uri, name).whenComplete(() {
    unawaited(_inflight.remove(name));
  });
}

/// The folder the glbs are kept in; tests point it elsewhere.
@visibleForTesting
Directory localGlbDirectory = Directory(
  '${Directory.systemTemp.path}/glb',
);

Future<String> _download(Uri uri, String name) async {
  final dir = localGlbDirectory;
  await dir.create(recursive: true);
  final file = File('${dir.path}/$name');
  if (file.existsSync() && file.lengthSync() > 0) {
    return file.uri.toString();
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  final part = File('${file.path}.part');
  try {
    final response = await (await client.getUrl(uri)).close().timeout(
      const Duration(seconds: 30),
    );
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw HttpException(
        'glb answered ${response.statusCode}',
        uri: uri.replace(query: ''),
      );
    }
    await response.pipe(part.openWrite()).timeout(const Duration(seconds: 90));
    await part.rename(file.path);
  } on Object {
    if (part.existsSync()) part.deleteSync();
    rethrow;
  } finally {
    client.close(force: true);
  }
  _prune(dir, keep: file.path);
  return file.uri.toString();
}

void _prune(Directory dir, {required String keep}) {
  try {
    final glbs =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.glb') && f.path != keep)
            .toList()
          ..sort(
            (a, b) => b.statSync().modified.compareTo(a.statSync().modified),
          );
    for (final old in glbs.skip(kLocalGlbKeep - 1)) {
      old.deleteSync();
    }
  } on FileSystemException {
    // A file in use or gone already: the next glb tries again.
  }
}

/// Reports why a 3D view could not be shown (the glb's download, or
/// model-viewer's own error with its type and source), so the failure
/// reaches the error log with its reason, not only as the Retry banner.
void reportGlbFailure(String reason) => FlutterError.reportError(
  FlutterErrorDetails(
    // A signed link's query is a credential: never logged.
    exception: GlbFailure(reason.replaceAll(RegExp(r'\?\S*'), '')),
    library: 'apparule 3D viewer',
    silent: true,
  ),
);

/// Why a glb could not be shown.
class GlbFailure implements Exception {
  const GlbFailure(this.reason);

  final String reason;

  @override
  String toString() => 'GlbFailure: $reason';
}

/// The script line that reports model-viewer's error with its reason on
/// [channel] as `error:<type> <message>`.
String glbErrorReportJs(String channel) =>
    "viewer.addEventListener('error', (event) => {"
    ' const d = (event && event.detail) || {};'
    ' const e = d.sourceError;'
    " $channel.postMessage('error:' + (d.type || 'error') + ' '"
    " + String((e && (e.message || e)) || ''));"
    ' });';

/// LocalGlb — the one way a model-viewer is given its glb: [builder] runs
/// with the glb's local source once [fetch] has it, nothing is drawn before
/// (the caller's skeleton stands over the stage), and a glb that cannot be
/// fetched calls [onFailed], the viewer's own failed state.
class LocalGlb extends StatefulWidget {
  const LocalGlb({
    required this.source,
    required this.onFailed,
    required this.builder,
    this.fetch = localGlbSource,
    super.key,
  });

  final String source;
  final VoidCallback onFailed;
  final Widget Function(BuildContext context, String source) builder;
  final GlbFetcher fetch;

  @override
  State<LocalGlb> createState() => _LocalGlbState();
}

class _LocalGlbState extends State<LocalGlb> {
  String? _local;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(LocalGlb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
      _local = null;
      _resolve();
    }
  }

  void _resolve() {
    final asked = widget.source;
    unawaited(
      widget
          .fetch(asked)
          .then(
            (local) {
              if (mounted && asked == widget.source) {
                setState(() => _local = local);
              }
            },
            onError: (Object error) {
              reportGlbFailure('download: $error');
              if (mounted && asked == widget.source) widget.onFailed();
            },
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final local = _local;
    return local == null
        ? const SizedBox.expand()
        : widget.builder(context, local);
  }
}
