import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/video_item.dart';
import 'artwork.dart';
import 'media_actions.dart';
import 'newpipe.dart';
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
/// Movies/Vplayer or Music/Vplayer folder.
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
    final temps = <File>[];
    try {
      final src = await YouTubeService.downloadSource(
        v.youtubeId!,
        audioOnly: audioOnly,
      );
      task.total = src.total;
      final safe = v.title
          .replaceAll(RegExp(r'[\\/:*?"<>|#]'), '_')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final name =
          '${safe.length > 80 ? safe.substring(0, 80) : safe}.${src.ext}';

      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      File tmp(String suffix) {
        final f = File('${dir.path}/dl_${stamp}_$suffix');
        temps.add(f);
        return f;
      }

      var lastNotify = DateTime.now();
      void onBytes(int n) {
        task.received += n;
        final now = DateTime.now();
        if (now.difference(lastNotify).inMilliseconds > 250) {
          lastNotify = now;
          notifyListeners();
        }
      }

      bool cancelled() => task.status == DownloadStatus.cancelled;
      late final File result;
      if (src.stream != null) {
        result = tmp('file.${src.ext}');
        await _streamTo(task, src.stream!, result, onBytes);
      } else {
        final vf = tmp('video.mp4');
        final af = tmp('audio.m4a');
        await NewPipe.downloadTo(
          src.videoUrl!,
          src.videoSize,
          vf,
          onBytes,
          cancelled: cancelled,
        );
        await NewPipe.downloadTo(
          src.audioUrl!,
          src.audioSize,
          af,
          onBytes,
          cancelled: cancelled,
        );
        result = tmp('joined.mp4');
        await NewPipe.mux(vf.path, af.path, result.path);
      }
      if (cancelled()) return;

      await MediaActions.saveToLibrary(result.path, name, audio: audioOnly);
      await Artwork.save(name, v);
      task.savedAs = audioOnly ? 'Music/Vplayer/$name' : 'Movies/Vplayer/$name';
      task.status = DownloadStatus.done;
    } catch (e) {
      if (task.status != DownloadStatus.cancelled) {
        task.status = DownloadStatus.failed;
        task.error = e.toString();
      }
    } finally {
      for (final f in temps) {
        try {
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      notifyListeners();
    }
  }

  Future<void> _streamTo(
    DownloadTask task,
    Stream<List<int>> stream,
    File file,
    void Function(int) onBytes,
  ) async {
    final sink = file.openWrite();
    final done = task._done = Completer<void>();
    task._sub = stream.listen(
      (chunk) {
        sink.add(chunk);
        onBytes(chunk.length);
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
