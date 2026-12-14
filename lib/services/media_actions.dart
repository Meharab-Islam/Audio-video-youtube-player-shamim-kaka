import 'dart:io';

import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/video_item.dart';
import 'storage.dart';

/// Delete / rename phone files and save downloads into the media library.
class MediaActions {
  static const _ch = MethodChannel('media_store');

  /// Deletes the file. Android shows its own "Allow delete?" dialog.
  static Future<bool> delete(VideoItem v) async {
    bool ok = false;
    if (v.assetId != null) {
      final deleted = await PhotoManager.editor.deleteWithIds([v.assetId!]);
      ok = deleted.contains(v.assetId);
    } else if (v.path != null) {
      final f = File(v.path!);
      if (await f.exists()) {
        await f.delete();
        ok = true;
      }
    }
    if (ok) await Storage.instance.forget(v.id);
    return ok;
  }

  /// Renames the file, keeping its extension. Returns the new display name
  /// or null if it failed / the user said no.
  static Future<String?> rename(VideoItem v, String newName) async {
    newName = newName.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (newName.isEmpty) return null;
    final dot = v.title.lastIndexOf('.');
    final ext = dot > 0 ? v.title.substring(dot) : '';
    if (ext.isNotEmpty && !newName.toLowerCase().endsWith(ext.toLowerCase())) {
      newName = '$newName$ext';
    }
    bool ok = false;
    if (v.assetId != null && Platform.isAndroid) {
      ok =
          await _ch.invokeMethod<bool>('rename', {
            'id': v.assetId,
            'name': newName,
            'audio': v.isAudio,
          }) ??
          false;
    } else if (v.path != null) {
      final f = File(v.path!);
      await f.rename('${f.parent.path}/$newName');
      ok = true;
    }
    if (!ok) return null;
    await Storage.instance.renameEverywhere(v.id, newName);
    return newName;
  }

  /// Copies a finished download into Movies/Vplayer or Music/Vplayer.
  static Future<void> saveToLibrary(
    String path,
    String name, {
    required bool audio,
  }) async {
    if (Platform.isAndroid) {
      await _ch.invokeMethod('saveToMediaStore', {
        'path': path,
        'name': name,
        'mime': audio ? 'audio/mp4' : 'video/mp4',
        'audio': audio,
      });
    } else {
      await PhotoManager.editor.saveVideo(File(path), title: name);
    }
  }
}
