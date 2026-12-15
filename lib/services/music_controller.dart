import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import '../models/video_item.dart';
import 'background_audio.dart';
import 'equalizer.dart';
import 'player_open.dart';
import 'settings.dart';
import 'storage.dart';
import 'video_library.dart';
import 'youtube_service.dart';

enum MusicRepeat { off, all, one }

/// One music player for the whole app. It lives outside any screen, so the
/// music keeps playing while the user moves around the app (mini player),
/// and with the screen off (notification).
class MusicController extends ChangeNotifier {
  MusicController._();
  static final MusicController instance = MusicController._();

  Player? _p;
  Player get player => _p ??= _create();

  List<VideoItem> _original = [];
  List<VideoItem> queue = [];
  int index = 0;
  VideoItem? get item =>
      queue.isEmpty || index >= queue.length ? null : queue[index];
  bool get active => item != null;

  bool ready = false;
  bool shuffle = false;
  MusicRepeat repeat = MusicRepeat.off;
  double speed = 1.0;
  bool muted = false;
  bool _completing = false;
  Timer? _saveTimer;

  /// Set by the open player screen: called when YouTube refuses a direct
  /// stream, so the screen can switch to the official player.
  void Function(VideoItem item, List<VideoItem> ytQueue)? onYouTubeBlocked;

  /// Short messages for the UI (errors).
  final message = ValueNotifier<String?>(null);

  Player _create() {
    final p = Player();
    Equalizer.instance.attach(p);
    Equalizer.instance.addListener(_applyVolume);
    p.stream.completed.listen((d) {
      if (d) _onCompleted();
    });
    p.stream.error.listen((e) => message.value = 'Playback error: $e');
    p.stream.playing.listen((_) {
      _sync();
      notifyListeners();
    });
    p.stream.buffering.listen((_) => _sync());
    p.stream.duration.listen((d) {
      final v = item;
      if (v != null) BackgroundAudio.instance?.setItem(v, d);
      _sync();
    });
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => save());
    return p;
  }

  bool isSameQueue(List<VideoItem> q, int i) =>
      active &&
      i < q.length &&
      item!.id == q[i].id &&
      _original.length == q.length;

  /// Starts playing [q] at [i]. If that song is already playing, nothing
  /// is restarted.
  Future<void> start(List<VideoItem> q, int i) async {
    if (isSameQueue(q, i)) return;
    save();
    _original = List.of(q);
    queue = List.of(q);
    index = i;
    shuffle = false;
    _attachBackground();
    await _open();
  }

  void _attachBackground() {
    BackgroundAudio.instance?.attach(
      play: () => player.play(),
      pause: () => player.pause(),
      next: () async => next(),
      previous: () async => previous(),
      seek: (d) => player.seek(d),
      stop: () => player.pause(),
    );
  }

  void _sync() {
    if (!active) return;
    BackgroundAudio.instance?.update(
      playing: player.state.playing,
      position: player.state.position,
      loading: !ready || player.state.buffering,
      speed: speed,
    );
  }

  /// Player volume: 100 x the equalizer's headroom/preamp gain.
  Future<void> _applyVolume() =>
      player.setVolume(muted ? 0 : 100 * Equalizer.instance.gainLinear);

  Future<void> _open() async {
    ready = false;
    // start() can be called from a screen's initState, i.e. while widgets
    // are building: notify after the current frame work, not inside it.
    scheduleMicrotask(notifyListeners);
    final v = item!;
    String? url;
    try {
      url = v.isYouTube
          ? await YouTubeService.audioUrl(v.youtubeId!)
          : await VideoLibrary.resolvePath(v);
    } catch (e) {
      debugPrint('[Music] open failed: $e');
      if (v.isYouTube) {
        await player.stop();
        final yt = queue.where((x) => x.isYouTube).toList();
        final cb = onYouTubeBlocked;
        stop();
        cb?.call(v, yt);
        return;
      }
      message.value = e.toString().replaceFirst('Exception: ', '');
    }
    if (url == null) {
      ready = true;
      notifyListeners();
      return;
    }
    final resume = resumePoint(
      Storage.instance.positionOf(v.id),
      v.durationSec,
    );
    await openAt(player, Media(url), resume);
    Equalizer.instance.reapply();
    await player.setRate(speed);
    await _applyVolume();
    await player.play();
    await ensureAt(player, resume);
    final total = player.state.duration;
    await Storage.instance.addToHistory(
      v.copyWith(
        path: v.isYouTube ? null : url,
        durationSec: total.inSeconds > 0 ? total.inSeconds : v.durationSec,
      ),
    );
    _completing = false;
    ready = true;
    notifyListeners();
    BackgroundAudio.instance?.setItem(v, player.state.duration);
    _sync();
  }

  void save() {
    final v = item;
    if (!ready || v == null || _p == null) return;
    Storage.instance.savePosition(
      v.id,
      player.state.position,
      player.state.duration,
    );
  }

  Future<void> _onCompleted() async {
    if (_completing || !active) return;
    _completing = true;
    await Storage.instance.savePosition(
      item!.id,
      player.state.duration,
      player.state.duration,
    );
    if (repeat == MusicRepeat.one) {
      go(index);
    } else if (index < queue.length - 1 && AppSettings.instance.autoPlayNext) {
      go(index + 1);
    } else if (repeat == MusicRepeat.all) {
      go(0);
    }
  }

  void go(int i) {
    if (i < 0 || i >= queue.length) return;
    save();
    index = i;
    _open();
  }

  bool get hasNext => index < queue.length - 1;
  void next() {
    if (hasNext) go(index + 1);
  }

  void previous() {
    if (player.state.position.inSeconds > 3 || index == 0) {
      player.seek(Duration.zero);
    } else {
      go(index - 1);
    }
  }

  void playOrPause() => player.playOrPause();
  void pause() {
    if (_p != null && player.state.playing) player.pause();
  }

  void seekBy(int s) {
    final max = player.state.duration;
    var t = player.state.position + Duration(seconds: s);
    if (t < Duration.zero) t = Duration.zero;
    if (max > Duration.zero && t > max) t = max;
    player.seek(t);
  }

  void toggleShuffle() {
    final current = item;
    if (current == null) return;
    shuffle = !shuffle;
    if (shuffle) {
      final rest = List.of(queue)..removeAt(index);
      rest.shuffle(Random());
      queue = [current, ...rest];
      index = 0;
    } else {
      queue = List.of(_original);
      index = max(0, queue.indexWhere((e) => e.id == current.id));
    }
    notifyListeners();
  }

  void cycleRepeat() {
    repeat = MusicRepeat.values[(repeat.index + 1) % MusicRepeat.values.length];
    notifyListeners();
  }

  void setSpeed(double s) {
    speed = s;
    player.setRate(s);
    _sync();
    notifyListeners();
  }

  void toggleMute() {
    muted = !muted;
    _applyVolume();
    notifyListeners();
  }

  void unmute() {
    if (!muted) return;
    muted = false;
    _applyVolume();
    notifyListeners();
  }

  /// Stops the music and closes the mini player.
  void stop() {
    save();
    if (_p != null) player.stop();
    queue = [];
    _original = [];
    index = 0;
    ready = false;
    BackgroundAudio.instance?.detach();
    notifyListeners();
  }

  @visibleForTesting
  void disposeForTest() {
    _saveTimer?.cancel();
    _p?.dispose();
    _p = null;
  }
}
