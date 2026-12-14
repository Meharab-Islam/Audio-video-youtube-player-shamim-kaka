import 'newpipe.dart';

import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/video_item.dart';

/// Stream URLs for one YouTube video. [audioUrl] is set when the video
/// stream has no sound of its own (HD video-only stream).
class YtStreams {
  final String url;
  final String? audioUrl;
  const YtStreams(this.url, [this.audioUrl]);
}

class YouTubeService {
  static final YoutubeExplode _yt = YoutubeExplode();
  static VideoSearchList? _lastList;

  static VideoItem _toItem(Video v) => VideoItem(
    id: 'yt:${v.id.value}',
    youtubeId: v.id.value,
    title: v.title,
    author: v.author,
    thumbUrl: v.thumbnails.mediumResUrl,
    kind: MediaKind.youtube,
    durationSec: v.duration?.inSeconds ?? 0,
  );

  /// Search YouTube. A pasted YouTube link opens that single video.
  static Future<List<VideoItem>> search(String query) async {
    final id = VideoId.parseVideoId(query);
    if (id != null) {
      _lastList = null;
      return [_toItem(await _yt.videos.get(id))];
    }
    _lastList = await _yt.search.search(query);
    return _lastList!.map(_toItem).toList();
  }

  static Future<List<VideoItem>> nextPage() async {
    final next = await _lastList?.nextPage();
    if (next == null) return [];
    _lastList = next;
    return next.map(_toItem).toList();
  }

  static RelatedVideosList? _lastRelated;

  /// View count / upload date line and related videos for the watch page.
  static Future<(String info, List<VideoItem> related)> details(
    String id,
  ) async {
    final v = await _yt.videos.get(id);
    final views = v.engagement.viewCount;
    final viewsText = views >= 1000000
        ? '${(views / 1000000).toStringAsFixed(1)}M views'
        : views >= 1000
        ? '${(views / 1000).toStringAsFixed(1)}K views'
        : '$views views';
    final date = v.uploadDate ?? v.publishDate;
    final info = [
      viewsText,
      if (date != null) '${date.day}/${date.month}/${date.year}',
    ].join('  •  ');
    _lastRelated = await _yt.videos.getRelatedVideos(v);
    return (info, _lastRelated?.map(_toItem).toList() ?? <VideoItem>[]);
  }

  static Future<List<VideoItem>> moreRelated() async {
    final next = await _lastRelated?.nextPage();
    if (next == null) return [];
    _lastRelated = next;
    return next.map(_toItem).toList();
  }

  static Future<StreamManifest> _manifest(String id) async {
    try {
      final m = await _yt.videos.streamsClient.getManifest(id);
      debugPrint(
        '[YT] manifest default: muxed=${m.muxed.length} '
        'video=${m.videoOnly.length} audio=${m.audioOnly.length}',
      );
      if (m.streams.isNotEmpty) return m;
    } catch (e) {
      debugPrint('[YT] manifest default failed: $e');
    }
    // Fallback clients in case the default one is blocked.
    try {
      return await _yt.videos.streamsClient.getManifest(
        id,
        ytClients: [YoutubeApiClient.android, YoutubeApiClient.androidVr],
      );
    } catch (e) {
      debugPrint('[YT] manifest fallback failed: $e');
      throw Exception(
        'YouTube is not providing the file for this video right now (bot check). '
        'Please try again later.',
      );
    }
  }

  /// What to download: a link, its size and file extension. NewPipe's
  /// extractor first (it still works when YouTube blocks other clients),
  /// youtube_explode as a fallback. Video = one file with video + audio.
  static Future<DownloadSource> downloadSource(
    String id, {
    required bool audioOnly,
  }) async {
    try {
      final s = await NewPipe.streams(id);
      if (!audioOnly) {
        // Best quality: separate video (up to 1080p) + audio, joined on
        // the phone after download.
        final v = s.bestVideoOnly();
        final a = s.bestAudio;
        if (v != null && a != null && a.ext == 'm4a') {
          final vs = await NewPipe.sizeOf(v.url);
          final as = await NewPipe.sizeOf(a.url);
          if (vs != null && as != null) {
            return DownloadSource.split('mp4', v.url, vs, a.url, as);
          }
        }
      }
      final pick = audioOnly ? s.bestAudio : s.bestMuxed;
      if (pick != null) {
        final size = await NewPipe.sizeOf(pick.url);
        if (size != null && size > 0) {
          return DownloadSource(
            pick.ext.isEmpty ? (audioOnly ? 'm4a' : 'mp4') : pick.ext,
            size,
            NewPipe.download(pick.url, size),
          );
        }
      }
      debugPrint('[YT] newpipe: no usable stream for $id');
    } catch (e) {
      debugPrint('[YT] newpipe failed: $e');
    }
    final m = await _manifest(id);
    StreamInfo info;
    if (audioOnly) {
      final mp4 = m.audioOnly
          .where((s) => s.container == StreamContainer.mp4)
          .toList();
      info = mp4.isNotEmpty
          ? mp4.withHighestBitrate()
          : m.audioOnly.withHighestBitrate();
    } else {
      if (m.muxed.isEmpty) {
        throw Exception('No downloadable stream is available for this video');
      }
      info = m.muxed.withHighestBitrate();
    }
    final ext = audioOnly && info.container.name == 'mp4'
        ? 'm4a'
        : info.container.name;
    return DownloadSource(
      ext,
      info.size.totalBytes,
      _yt.videos.streamsClient.get(info),
    );
  }

  /// Best audio-only stream (for the audio player).
  static Future<String> audioUrl(String id) async {
    try {
      final a = (await NewPipe.streams(id)).bestAudio;
      if (a != null) return a.url;
    } catch (e) {
      debugPrint('[YT] newpipe audio failed: $e');
    }
    final m = await _manifest(id);
    if (m.audioOnly.isNotEmpty) {
      return m.audioOnly.withHighestBitrate().url.toString();
    }
    return m.muxed.withHighestBitrate().url.toString();
  }

  /// Video stream. [hd] = up to 1080p video + separate audio track;
  /// otherwise the 360p muxed stream (video + audio in one).
  static Future<YtStreams> videoStreams(String id, {bool hd = true}) async {
    try {
      final s = await NewPipe.streams(id);
      final v = hd ? s.bestVideoOnly() : null;
      final a = s.bestAudio;
      if (v != null && a != null) return YtStreams(v.url, a.url);
      final mx = s.bestMuxed;
      if (mx != null) return YtStreams(mx.url);
    } catch (e) {
      debugPrint('[YT] newpipe video failed: $e');
    }
    final m = await _manifest(id);
    if (hd && m.videoOnly.isNotEmpty && m.audioOnly.isNotEmpty) {
      final candidates = m.videoOnly
          .where(
            (s) =>
                s.container == StreamContainer.mp4 &&
                s.videoResolution.height <= 1080,
          )
          .toList();
      if (candidates.isNotEmpty) {
        final best = candidates.sortByVideoQuality().first;
        final audio = m.audioOnly.withHighestBitrate();
        return YtStreams(best.url.toString(), audio.url.toString());
      }
    }
    if (m.muxed.isNotEmpty) {
      return YtStreams(m.muxed.withHighestBitrate().url.toString());
    }
    throw Exception('No playable stream was found for this video');
  }
}

class DownloadSource {
  final String ext;
  final int total;

  /// One file: just stream it.
  final Stream<List<int>>? stream;

  /// Two files (video-only + audio) that are joined after download.
  final String? videoUrl, audioUrl;
  final int videoSize, audioSize;

  const DownloadSource(this.ext, this.total, Stream<List<int>> this.stream)
    : videoUrl = null,
      audioUrl = null,
      videoSize = 0,
      audioSize = 0;

  const DownloadSource.split(
    this.ext,
    String this.videoUrl,
    this.videoSize,
    String this.audioUrl,
    this.audioSize,
  ) : total = videoSize + audioSize,
      stream = null;
}
