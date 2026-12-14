import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class NpStream {
  final String url;
  final String ext;
  final int bitrate;
  final int height;
  final String codec;
  const NpStream(
    this.url,
    this.ext, {
    this.bitrate = 0,
    this.height = 0,
    this.codec = '',
  });
}

class NpStreams {
  final List<NpStream> audio;
  final List<NpStream> muxed;
  final List<NpStream> videoOnly;
  const NpStreams(this.audio, this.muxed, this.videoOnly);

  NpStream? get bestAudio {
    if (audio.isEmpty) return null;
    final m4a = audio.where((a) => a.ext == 'm4a').toList();
    final list = m4a.isNotEmpty ? m4a : audio;
    return list.reduce((a, b) => a.bitrate >= b.bitrate ? a : b);
  }

  NpStream? get bestMuxed => muxed.isEmpty
      ? null
      : muxed.reduce((a, b) => a.height >= b.height ? a : b);

  NpStream? bestVideoOnly({int maxHeight = 1080}) {
    final ok = videoOnly
        .where((v) => v.ext == 'mp4' && v.height <= maxHeight)
        .where((v) => v.codec.isEmpty || v.codec.startsWith('avc'))
        .toList();
    if (ok.isEmpty) return null;
    return ok.reduce((a, b) => a.height >= b.height ? a : b);
  }
}

/// YouTube stream links from NewPipe's extractor (Android side).
class NewPipe {
  static const _ch = MethodChannel('newpipe');
  static const userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0';

  static final Map<String, (DateTime, NpStreams)> _cache = {};

  static Future<NpStreams> streams(String id) async {
    final hit = _cache[id];
    if (hit != null && DateTime.now().difference(hit.$1).inMinutes < 30) {
      return hit.$2;
    }
    final raw = await _ch.invokeMapMethod<String, dynamic>('streams', {
      'id': id,
    });
    List<NpStream> list(String key) => [
      for (final m in (raw?[key] as List? ?? const []))
        NpStream(
          m['url'] as String,
          (m['ext'] as String?) ?? '',
          bitrate: (m['bitrate'] as int?) ?? 0,
          height: (m['height'] as int?) ?? 0,
          codec: (m['codec'] as String?) ?? '',
        ),
    ];
    final s = NpStreams(list('audio'), list('muxed'), list('videoOnly'));
    debugPrint(
      '[NewPipe] $id audio=${s.audio.length} muxed=${s.muxed.length} '
      'videoOnly=${s.videoOnly.length}',
    );
    _cache[id] = (DateTime.now(), s);
    return s;
  }

  /// Joins a video-only mp4 and an m4a into one mp4 (Android MediaMuxer).
  static Future<void> mux(String video, String audio, String out) =>
      _ch.invokeMethod('mux', {'video': video, 'audio': audio, 'out': out});

  /// Downloads [url] into [file]; [onBytes] gets the size of each piece.
  static Future<void> downloadTo(
    String url,
    int total,
    File file,
    void Function(int) onBytes, {
    bool Function()? cancelled,
  }) async {
    final sink = file.openWrite();
    try {
      await for (final c in download(url, total)) {
        if (cancelled?.call() ?? false) throw Exception('cancelled');
        sink.add(c);
        onBytes(c.length);
      }
    } finally {
      await sink.close();
    }
  }

  /// Total size of [url] in bytes (null if the server does not say).
  static Future<int?> sizeOf(String url) async {
    final c = HttpClient();
    try {
      final req = await c.getUrl(Uri.parse(url));
      req.headers
        ..set(HttpHeaders.userAgentHeader, userAgent)
        ..set(HttpHeaders.rangeHeader, 'bytes=0-0');
      final res = await req.close();
      await res.drain<void>();
      final cr = res.headers.value(HttpHeaders.contentRangeHeader);
      final total = cr?.split('/').last;
      return total == null ? null : int.tryParse(total);
    } finally {
      c.close(force: true);
    }
  }

  /// Downloads [url] in ranged pieces (YouTube slows down or cuts plain
  /// whole-file requests).
  static Stream<List<int>> download(String url, int total) async* {
    const piece = 8 * 1024 * 1024;
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      var start = 0;
      while (start < total) {
        final end = (start + piece - 1).clamp(0, total - 1);
        var tries = 0;
        while (true) {
          try {
            final req = await c.getUrl(Uri.parse(url));
            req.headers
              ..set(HttpHeaders.userAgentHeader, userAgent)
              ..set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
            final res = await req.close();
            if (res.statusCode != 206 && res.statusCode != 200) {
              await res.drain<void>();
              throw HttpException('HTTP ${res.statusCode}');
            }
            yield* res;
            break;
          } catch (e) {
            if (++tries >= 3) rethrow;
            await Future<void>.delayed(Duration(seconds: tries));
          }
        }
        start = end + 1;
      }
    } finally {
      c.close(force: true);
    }
  }
}
