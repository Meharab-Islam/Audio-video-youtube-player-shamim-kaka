import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/video_item.dart';

/// Cover pictures for downloaded YouTube songs/videos. Saved as a jpg in
/// the app's own folder, keyed by the downloaded file's name, so the
/// lists, players, mini player and notification can show it.
class Artwork {
  static Directory? _dir;
  static final Set<String> _have = {};

  static String _key(String fileName) =>
      fileName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');

  static Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/artwork');
    if (!await d.exists()) await d.create(recursive: true);
    _dir = d;
    for (final f in d.listSync().whereType<File>()) {
      final n = f.uri.pathSegments.last;
      if (n.endsWith('.jpg')) _have.add(n.substring(0, n.length - 4));
    }
  }

  /// Path of the saved cover for a phone file, or null.
  static String? forName(String fileName) {
    final d = _dir;
    if (d == null) return null;
    final k = _key(fileName);
    return _have.contains(k) ? '${d.path}/$k.jpg' : null;
  }

  /// Downloads the best YouTube thumbnail for [v] as the cover of
  /// [fileName]. Never throws: a missing cover is not a failed download.
  static Future<void> save(String fileName, VideoItem v) async {
    final d = _dir;
    final id = v.youtubeId;
    if (d == null || id == null) return;
    final c = HttpClient();
    try {
      for (final q in ['maxresdefault', 'sddefault', 'hqdefault']) {
        final req = await c.getUrl(
          Uri.parse('https://i.ytimg.com/vi/$id/$q.jpg'),
        );
        final res = await req.close();
        if (res.statusCode != 200) {
          await res.drain<void>();
          continue;
        }
        final bytes = await consolidateHttpClientResponseBytes(res);
        if (bytes.length < 2000) continue; // grey placeholder
        final k = _key(fileName);
        await File('${d.path}/$k.jpg').writeAsBytes(bytes, flush: true);
        _have.add(k);
        return;
      }
    } catch (e) {
      debugPrint('[Artwork] $fileName: $e');
    } finally {
      c.close(force: true);
    }
  }
}
