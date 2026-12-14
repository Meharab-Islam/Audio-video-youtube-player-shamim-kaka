import 'package:audio_service/audio_service.dart';

import '../models/video_item.dart';

/// Keeps music playing with the screen off: runs an Android foreground
/// media service and shows play / pause / next controls in the
/// notification and on the lock screen. The audio player screen plugs its
/// own callbacks in while it is open.
class BackgroundAudio extends BaseAudioHandler with SeekHandler {
  static BackgroundAudio? _instance;
  static BackgroundAudio? get instance => _instance;

  static Future<void> init() async {
    try {
      _instance = await AudioService.init(
        builder: BackgroundAudio.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.shamim.video_player_app.audio',
          androidNotificationChannelName: 'Music playback',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
        ),
      );
    } catch (_) {
      _instance = null; // app still works, just without background mode
    }
  }

  Future<void> Function()? _play, _pause, _next, _prev, _stop;
  Future<void> Function(Duration)? _seek;

  void attach({
    required Future<void> Function() play,
    required Future<void> Function() pause,
    required Future<void> Function() next,
    required Future<void> Function() previous,
    required Future<void> Function(Duration) seek,
    required Future<void> Function() stop,
  }) {
    _play = play;
    _pause = pause;
    _next = next;
    _prev = previous;
    _seek = seek;
    _stop = stop;
  }

  void detach() {
    _play = _pause = _next = _prev = _stop = null;
    _seek = null;
    playbackState.add(
      playbackState.value.copyWith(
        playing: false,
        processingState: AudioProcessingState.idle,
      ),
    );
  }

  void setItem(VideoItem v, Duration duration) {
    mediaItem.add(
      MediaItem(
        id: v.id,
        title: v.title,
        artist: v.author ?? (v.isYouTube ? 'YouTube' : 'Music'),
        duration: duration > Duration.zero ? duration : null,
        artUri: v.thumbUrl == null
            ? null
            : v.thumbUrl!.startsWith('/')
            ? Uri.file(v.thumbUrl!)
            : Uri.tryParse(v.thumbUrl!),
      ),
    );
  }

  void update({
    required bool playing,
    required Duration position,
    required bool loading,
    double speed = 1.0,
  }) {
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: loading
            ? AudioProcessingState.loading
            : AudioProcessingState.ready,
        playing: playing,
        updatePosition: position,
        speed: speed,
      ),
    );
  }

  @override
  Future<void> play() async => _play?.call();
  @override
  Future<void> pause() async => _pause?.call();
  @override
  Future<void> skipToNext() async => _next?.call();
  @override
  Future<void> skipToPrevious() async => _prev?.call();
  @override
  Future<void> seek(Duration position) async => _seek?.call(position);
  @override
  Future<void> stop() async {
    await _stop?.call();
    await super.stop();
  }
}
