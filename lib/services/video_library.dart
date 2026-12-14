import 'dart:typed_data';

import 'package:photo_manager/photo_manager.dart';

import '../models/video_item.dart';

/// Reads all videos stored on the phone.
class VideoLibrary {
  static final Map<String, Uint8List?> _thumbCache = {};

  static Future<bool> requestPermission(
      {RequestType type = RequestType.video}) async {
    final state = await PhotoManager.requestPermissionExtend(
      requestOption: PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: type,
          mediaLocation: false,
        ),
      ),
    );
    return state.hasAccess;
  }

  /// Returns every video on the device, newest first.
  static Future<List<VideoItem>> loadAll() async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.video,
      onlyAll: true,
      filterOption: FilterOptionGroup(
        orders: [
          const OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      ),
    );
    if (paths.isEmpty) return [];
    final all = paths.first;
    final count = await all.assetCountAsync;
    final assets = await all.getAssetListRange(start: 0, end: count);
    return assets
        .map((a) => VideoItem(
              id: 'asset:${a.id}',
              assetId: a.id,
              title: a.title ?? 'Video',
              durationSec: a.duration,
            ))
        .toList();
  }

  /// Every audio/music file on the device (Android), sorted by name.
  static Future<List<VideoItem>> loadAudio() async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.audio,
      onlyAll: true,
    );
    if (paths.isEmpty) return [];
    final all = paths.first;
    final count = await all.assetCountAsync;
    final assets = await all.getAssetListRange(start: 0, end: count);
    final items = assets
        .where((a) => !_isWhatsAppVoice(a))
        .map((a) => VideoItem(
              id: 'asset:${a.id}',
              assetId: a.id,
              title: a.title ?? 'Audio',
              kind: MediaKind.audio,
              durationSec: a.duration,
            ))
        .toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return items;
  }

  /// WhatsApp (and WhatsApp Business) voice messages are not music:
  /// they live in "WhatsApp Voice Notes" and are named PTT-....opus.
  static bool _isWhatsAppVoice(AssetEntity a) {
    final path = (a.relativePath ?? '').toLowerCase();
    final name = (a.title ?? '').toLowerCase();
    return path.contains('voice notes') ||
        (name.startsWith('ptt-') && name.endsWith('.opus'));
  }

  /// Video folders (Camera, WhatsApp, Download, ...).
  static Future<List<AssetPathEntity>> folders() =>
      PhotoManager.getAssetPathList(type: RequestType.video);

  static Future<List<VideoItem>> loadFolder(AssetPathEntity folder) async {
    final count = await folder.assetCountAsync;
    final assets = await folder.getAssetListRange(start: 0, end: count);
    return assets
        .map((a) => VideoItem(
              id: 'asset:${a.id}',
              assetId: a.id,
              title: a.title ?? 'Video',
              durationSec: a.duration,
            ))
        .toList();
  }

  /// Gets a real file path we can hand to the player.
  static Future<String?> resolvePath(VideoItem v) async {
    if (v.assetId == null) return v.path;
    final asset = await AssetEntity.fromId(v.assetId!);
    final file = await asset?.file;
    return file?.path ?? v.path;
  }

  static Future<Uint8List?> thumbnail(VideoItem v) async {
    if (v.assetId == null || v.isAudio) return null;
    if (_thumbCache.containsKey(v.assetId)) return _thumbCache[v.assetId];
    final asset = await AssetEntity.fromId(v.assetId!);
    final data =
        await asset?.thumbnailDataWithSize(const ThumbnailSize(240, 160));
    _thumbCache[v.assetId!] = data;
    return data;
  }
}
