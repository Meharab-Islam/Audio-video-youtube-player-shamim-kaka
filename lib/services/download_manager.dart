import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/video_item.dart';
import 'media_actions.dart';
import 'youtube_service.dart';

enum DownloadStatus { running, done, failed, cancelled }

class DownloadTask {
  final VideoItem video;
  final bool audioOnly;
  DownloadStatus status = DownloadStatus.running;
  int received = 0;
  int total = 0;
  String? error;
  String? savedAs;
  StreamSubscription<List<int>>? _sub;
  Completer<void>? _done;

  DownloadTask(this.video, this.audioOnly);

  double? get progress => total > 0 ? received / total : null;
}

/// Downloads YouTube videos / audio and saves them into the phone's
/// Movies/MediaPlayer or Music/MediaPlayer folder.
class DownloadManager extends ChangeNotifier {
  DownloadManager._();
  static final DownloadManager instance = DownloadManager._();

  final List<DownloadTask> tasks = [];

  int get activeCount =>
      tasks.where((t) => t.status == DownloadStatus.running).length;

  Future<void> start(VideoItem v, {required bool audioOnly}) async {
    final task = DownloadTask(v, audioOnly);
    tasks.insert(0, task);
    notifyListeners();
    File? tmp;
    try {
      final (info, stream) = await YouTubeService.downloadStream(v.youtubeId!,
          audioOnly: audioOnly);
      task.total = info.size.totalBytes;
      final ext = audioOnly && info.container.name == 'mp4'
          ? 'm4a'
          : info.container.name;
      final safe = v.title
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final name = '${safe.length > 80 ? safe.substring(0, 80) : safe}.$ext';

      final dir = await getTemporaryDirectory();
      tmp = File('${dir.path}/dl_${DateTime.now().millisecondsSinceEpoch}.$ext');
      final sink = tmp.openWrite();
      final done = task._done = Completer<void>();
      var lastNotify = DateTime.now();
      task._sub = stream.listen(
        (chunk) {
          sink.add(chunk);
          task.received += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastNotify).inMilliseconds > 250) {
            lastNotify = now;
            notifyListeners();
          }
        },
        onError: (Object e) {
          if (!done.isCompleted) done.completeError(e);
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
        cancelOnError: true,
      );
      try {
        await done.future;
      } finally {
        await sink.close();
      }
      if (task.status == DownloadStatus.cancelled) return;

      await MediaActions.saveToLibrary(tmp.path, name, audio: audioOnly);
      task.savedAs = audioOnly
          ? 'Music/MediaPlayer/$name'
          : 'Movies/MediaPlayer/$name';
      task.status = DownloadStatus.done;
    } catch (e) {
      if (task.status != DownloadStatus.cancelled) {
        task.status = DownloadStatus.failed;
        task.error = e.toString();
      }
    } finally {
      if (tmp != null && await tmp.exists()) {
        try {
          await tmp.delete();
        } catch (_) {}
      }
      notifyListeners();
    }
  }

  void cancel(DownloadTask t) {
    if (t.status != DownloadStatus.running) return;
    t.status = DownloadStatus.cancelled;
    t._sub?.cancel();
    if (t._done?.isCompleted == false) t._done!.complete();
    notifyListeners();
  }

  void retry(DownloadTask t) {
    tasks.remove(t);
    start(t.video, audioOnly: t.audioOnly);
  }

  void clearFinished() {
    tasks.removeWhere((t) => t.status != DownloadStatus.running);
    notifyListeners();
  }
}
