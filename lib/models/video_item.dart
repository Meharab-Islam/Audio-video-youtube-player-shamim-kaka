enum MediaKind { video, audio, youtube }

/// A playable item: a phone video/audio (assetId), a picked file (path)
/// or a YouTube video (youtubeId).
class VideoItem {
  final String id;
  final String title;
  final String? path;
  final String? assetId;
  final String? youtubeId;
  final String? thumbUrl;
  final String? author;
  final MediaKind kind;
  final int durationSec;

  const VideoItem({
    required this.id,
    required this.title,
    this.path,
    this.assetId,
    this.youtubeId,
    this.thumbUrl,
    this.author,
    this.kind = MediaKind.video,
    this.durationSec = 0,
  });

  bool get isAudio => kind == MediaKind.audio;
  bool get isYouTube => kind == MediaKind.youtube;

  /// WhatsApp files (PTT-/AUD-/VID-/IMG-yyyymmdd-WAnnnn) are kept out of
  /// the app everywhere: lists, history and playlists.
  static final _waName = RegExp(
    r'^(ptt|aud|vid|img|doc)-\d{8}-wa\d+',
    caseSensitive: false,
  );
  static bool isWhatsAppName(String name) => _waName.hasMatch(name);
  bool get isWhatsApp => !isYouTube && isWhatsAppName(title);

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'path': path,
    'assetId': assetId,
    'youtubeId': youtubeId,
    'thumbUrl': thumbUrl,
    'author': author,
    'kind': kind.name,
    'durationSec': durationSec,
  };

  factory VideoItem.fromJson(Map<String, dynamic> j) => VideoItem(
    id: j['id'] as String,
    title: j['title'] as String? ?? 'Video',
    path: j['path'] as String?,
    assetId: j['assetId'] as String?,
    youtubeId: j['youtubeId'] as String?,
    thumbUrl: j['thumbUrl'] as String?,
    author: j['author'] as String?,
    kind: MediaKind.values.asNameMap()[j['kind']] ?? MediaKind.video,
    durationSec: j['durationSec'] as int? ?? 0,
  );

  VideoItem copyWith({String? path, int? durationSec, String? title}) =>
      VideoItem(
        id: id,
        title: title ?? this.title,
        path: path ?? this.path,
        assetId: assetId,
        youtubeId: youtubeId,
        thumbUrl: thumbUrl,
        author: author,
        kind: kind,
        durationSec: durationSec ?? this.durationSec,
      );
}

class Playlist {
  final String name;
  final List<VideoItem> videos;

  /// [MediaKind.audio] for a song playlist, [MediaKind.video] for a video
  /// one, null for old playlists whose type is not known yet.
  MediaKind? kind;

  Playlist({required this.name, List<VideoItem>? videos, this.kind})
    : videos = videos ?? [];

  /// The type of this playlist, guessed from its content if not set.
  MediaKind? get type {
    if (kind != null) return kind;
    if (videos.isEmpty) return null;
    return videos.first.isAudio ? MediaKind.audio : MediaKind.video;
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'kind': kind?.name,
    'videos': videos.map((v) => v.toJson()).toList(),
  };

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
    name: j['name'] as String,
    kind: MediaKind.values.asNameMap()[j['kind']],
    videos: (j['videos'] as List)
        .map((e) => VideoItem.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );
}
