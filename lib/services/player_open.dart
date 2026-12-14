import 'package:media_kit/media_kit.dart';

/// Opens [media] so playback starts exactly at [start].
///
/// Calling `seek()` right after `open()` is often ignored on Android (the
/// file isn't ready yet), which made "resume" start from 0. Instead we set
/// mpv's `start` option, which is applied while the file loads.
Future<void> openAt(Player p, Media media, Duration start) async {
  final native = p.platform;
  if (native is NativePlayer) {
    final value = start > Duration.zero
        ? (start.inMilliseconds / 1000).toStringAsFixed(3)
        : 'none';
    await native.setProperty('start', value);
  }
  await p.open(media, play: false);
}

/// Safety net: once playing, if we're still far from [start], seek again.
Future<void> ensureAt(Player p, Duration start) async {
  if (start <= Duration.zero) return;
  for (var i = 0; i < 2; i++) {
    await Future.delayed(const Duration(milliseconds: 700));
    if (p.state.duration == Duration.zero) continue;
    if ((p.state.position - start).abs() < const Duration(seconds: 3)) return;
    await p.seek(start);
  }
}

/// Saved position worth resuming from (not at the very start or end)?
Duration resumePoint(Duration saved, int durationSec) {
  if (saved < const Duration(seconds: 3)) return Duration.zero;
  if (durationSec > 0 &&
      saved > Duration(seconds: durationSec) - const Duration(seconds: 5)) {
    return Duration.zero;
  }
  return saved;
}
