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
      String id) async {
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
      debugPrint('[YT] manifest default: muxed=${m.muxed.length} '
          'video=${m.videoOnly.length} audio=${m.audioOnly.length}');
      if (m.streams.isNotEmpty) return m;
    } catch (e) {
      debugPrint('[YT] manifest default failed: $e');
    }
    // Fallback clients in case the default one is blocked.
    try {
      return await _yt.videos.streamsClient.getManifest(id, ytClients: [
        YoutubeApiClient.android,
        YoutubeApiClient.androidVr,
      ]);
    } catch (e) {
      debugPrint('[YT] manifest fallback failed: $e');
      throw Exception(
          'YouTube ei video ta app e chalate dicche na. Music company '
          '(G Series, T-Series etc.) er official gaan e eta beshi hoy. '
          'Onno upload (lyrics / cover / audio version) try koro.');
    }
  }

  /// Picks the stream to download. Video = combined video+audio stream
  /// (one file, plays everywhere). Audio = best m4a audio.
  static Future<(StreamInfo, Stream<List<int>>)> downloadStream(String id,
      {required bool audioOnly}) async {
    final m = await _manifest(id);
    StreamInfo info;
    if (audioOnly) {
      final mp4 =
          m.audioOnly.where((s) => s.container == StreamContainer.mp4).toList();
      info = mp4.isNotEmpty
          ? mp4.withHighestBitrate()
          : m.audioOnly.withHighestBitrate();
    } else {
      if (m.muxed.isEmpty) {
        throw Exception('Ei video te download korar moto stream nei');
      }
      info = m.muxed.withHighestBitrate();
    }
    return (info, _yt.videos.streamsClient.get(info));
  }

  /// Best audio-only stream (for the audio player).
  static Future<String> audioUrl(String id) async {
    final m = await _manifest(id);
    if (m.audioOnly.isNotEmpty) {
      return m.audioOnly.withHighestBitrate().url.toString();
    }
    return m.muxed.withHighestBitrate().url.toString();
  }

  /// Video stream. [hd] = up to 1080p video + separate audio track;
  /// otherwise the 360p muxed stream (video + audio in one).
  static Future<YtStreams> videoStreams(String id, {bool hd = true}) async {
    final m = await _manifest(id);
    if (hd && m.videoOnly.isNotEmpty && m.audioOnly.isNotEmpty) {
      final candidates = m.videoOnly
          .where((s) =>
              s.container == StreamContainer.mp4 &&
              s.videoResolution.height <= 1080)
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
    throw Exception('Ei video er kono playable stream paoa jayni');
  }
}
