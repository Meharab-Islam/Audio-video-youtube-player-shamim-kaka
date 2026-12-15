import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';

import '../models/video_item.dart';
import '../services/music_controller.dart';
import '../services/player_open.dart';
import '../services/settings.dart';
import '../services/storage.dart';
import '../services/video_library.dart';
import '../services/youtube_service.dart';
import '../utils/format.dart';

class PlayerScreen extends StatefulWidget {
  final List<VideoItem> queue;
  final int startIndex;
  const PlayerScreen({super.key, required this.queue, this.startIndex = 0});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

enum _Drag { none, brightness, volume, seek }

class _PlayerScreenState extends State<PlayerScreen> {
  final Player _player = Player(
    configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn),
  );
  late final VideoController _controller = VideoController(_player);
  final List<StreamSubscription> _subs = [];
  Timer? _saveTimer, _hideTimer, _hudTimer, _tapSeekTimer;

  late int _index = widget.startIndex;
  VideoItem get _video => widget.queue[_index];
  bool get _hasPrev => _index > 0;
  bool get _hasNext => _index < widget.queue.length - 1;

  bool _ready = false;
  String? _error;
  bool _controlsVisible = true;
  bool _locked = false;
  bool _completing = false;
  bool _hd = true;
  bool _autoOriented = false;

  double _speed = 1.0;
  bool _boosting = false; // long-press 2x
  BoxFit _fit = BoxFit.contain;

  // Gestures
  _Drag _drag = _Drag.none;
  double _brightness = 0.5;
  double _volume = 0.5;
  bool _muted = false;
  double _dragSeekStartMs = 0;
  double _dragSeekDeltaMs = 0;
  double? _sliderDragMs;
  int _tapSeekSum = 0;

  // HUD (centre / side feedback)
  IconData? _hudIcon;
  String? _hudText;
  double? _hudLevel;
  Alignment _hudAlign = Alignment.center;

  @override
  void initState() {
    super.initState();
    MusicController.instance.pause(); // video takes over the sound
    VolumeController.instance.showSystemUI = false;
    _initLevels();
    _subs
      ..add(
        _player.stream.completed.listen((d) {
          if (d) _onCompleted();
        }),
      )
      ..add(
        _player.stream.playing.listen((_) {
          if (mounted) setState(() {});
          _scheduleHide();
        }),
      )
      ..add(
        _player.stream.error.listen((e) {
          if (mounted) _snack('Playback error: $e');
        }),
      )
      ..add(_player.stream.width.listen((_) => _autoOrient()))
      ..add(
        _player.stream.log.listen(
          (l) => debugPrint('[mpv] ${l.level} ${l.prefix}: ${l.text.trim()}'),
        ),
      );
    _saveTimer = Timer.periodic(const Duration(seconds: 4), (_) => _save());
    _openCurrent();
  }

  Future<void> _initLevels() async {
    final s = AppSettings.instance;
    try {
      if (s.rememberBrightness && s.savedBrightness != null) {
        _brightness = s.savedBrightness!;
        await ScreenBrightness.instance.setApplicationScreenBrightness(
          _brightness,
        );
      } else {
        _brightness = await ScreenBrightness.instance.application;
      }
    } catch (_) {}
    try {
      _volume = await VolumeController.instance.getVolume();
    } catch (_) {}
  }

  void _snack(String msg, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          action: action,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  // ================================================================ playback
  Future<void> _openCurrent() async {
    setState(() {
      _ready = false;
      _completing = false;
      _error = null;
    });
    final v = _video;
    final start = resumePoint(Storage.instance.positionOf(v.id), v.durationSec);
    String? path;
    try {
      if (v.isYouTube) {
        path = await _openYouTube(v.youtubeId!, start);
      } else {
        path = await VideoLibrary.resolvePath(v);
        if (path != null) await openAt(_player, Media(path), start);
      }
    } catch (e, st) {
      debugPrint('[Player] open failed: $e\n$st');
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
      return;
    }
    if (path == null) {
      if (mounted) setState(() => _error = 'Could not find the video file');
      return;
    }
    await _player.setRate(_speed);
    await _player.play();
    await ensureAt(_player, start);

    final total = _player.state.duration;
    await Storage.instance.addToHistory(
      v.copyWith(
        path: v.isYouTube ? null : path,
        durationSec: total.inSeconds > 0 ? total.inSeconds : v.durationSec,
      ),
    );
    if (!mounted) return;
    setState(() => _ready = true);
    if (start > Duration.zero) {
      _snack(
        'Resumed from ${formatDuration(start)}',
        action: SnackBarAction(
          label: 'Start over',
          onPressed: () => _player.seek(Duration.zero),
        ),
      );
    }
    _scheduleHide();
  }

  Future<String> _openYouTube(String id, Duration start) async {
    var s = await YouTubeService.videoStreams(id, hd: _hd);
    try {
      await openAt(_player, Media(s.url), start);
      if (s.audioUrl != null) {
        await _player.setAudioTrack(AudioTrack.uri(s.audioUrl!));
      }
    } catch (_) {
      if (s.audioUrl == null) rethrow;
      s = await YouTubeService.videoStreams(id, hd: false);
      await openAt(_player, Media(s.url), start);
    }
    return s.url;
  }

  void _save() {
    if (!_ready) return;
    Storage.instance.savePosition(
      _video.id,
      _player.state.position,
      _player.state.duration,
    );
  }

  Future<void> _onCompleted() async {
    if (_completing || !_ready) return;
    _completing = true;
    await Storage.instance.savePosition(
      _video.id,
      _player.state.duration,
      _player.state.duration,
    );
    if (_hasNext && AppSettings.instance.autoPlayNext) {
      _goTo(_index + 1);
    } else if (mounted) {
      setState(() => _controlsVisible = true);
    }
  }

  void _goTo(int i) {
    if (i < 0 || i >= widget.queue.length) return;
    _save();
    setState(() {
      _index = i;
      _autoOriented = false;
    });
    _openCurrent();
  }

  void _seekTo(Duration d) {
    final max = _player.state.duration;
    if (d < Duration.zero) d = Duration.zero;
    if (max > Duration.zero && d > max) d = max;
    _player.seek(d);
  }

  void _seekBy(int s) => _seekTo(_player.state.position + Duration(seconds: s));

  /// Always start in portrait; landscape only via the rotate button.
  void _autoOrient() {
    if (_autoOriented) return;
    _autoOriented = true;
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  }

  void _rotate() {
    final land = MediaQuery.of(context).orientation == Orientation.landscape;
    SystemChrome.setPreferredOrientations(
      land
          ? [DeviceOrientation.portraitUp]
          : [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    );
  }

  void _cycleFit() {
    const fits = [BoxFit.contain, BoxFit.cover, BoxFit.fill];
    const names = ['Fit to screen', 'Crop / Zoom', 'Stretch'];
    final i = (fits.indexOf(_fit) + 1) % fits.length;
    setState(() => _fit = fits[i]);
    _hud(Icons.aspect_ratio, names[i]);
  }

  // =============================================================== volume
  Future<void> _setVolume(double v) async {
    _volume = v.clamp(0.0, 1.0);
    if (_muted && _volume > 0) {
      _muted = false;
      _player.setVolume(100);
    }
    await VolumeController.instance.setVolume(_volume);
    if (mounted) setState(() {});
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _player.setVolume(_muted ? 0 : 100);
    _hud(
      _muted ? Icons.volume_off : Icons.volume_up,
      _muted ? 'Muted' : 'Sound on',
    );
  }

  // ============================================================ controls
  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_player.state.playing) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  void _hud(
    IconData? icon,
    String? text, {
    double? level,
    Alignment align = Alignment.center,
    bool sticky = false,
  }) {
    setState(() {
      _hudIcon = icon;
      _hudText = text;
      _hudLevel = level;
      _hudAlign = align;
    });
    _hudTimer?.cancel();
    if (!sticky) {
      _hudTimer = Timer(const Duration(milliseconds: 800), _clearHud);
    }
  }

  void _clearHud() {
    if (mounted) {
      setState(() {
        _hudIcon = null;
        _hudText = null;
        _hudLevel = null;
      });
    }
  }

  // ============================================================ gestures
  // Heights of the control bars; gestures ignore these zones while shown.
  static const double _topBarHeight = 56;
  static const double _bottomBarHeight = 130;

  Offset? _doubleTapAt;

  void _onDoubleTap(double width) {
    final at = _doubleTapAt;
    if (at == null || _locked) return;
    final forward = at.dx > width / 2;
    // Consecutive double taps on the same side add up: 10, 20, 30...
    if ((_tapSeekSum > 0) != forward) _tapSeekSum = 0;
    _tapSeekSum += forward ? 10 : -10;
    _seekBy(forward ? 10 : -10);
    _hud(
      forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
      '${_tapSeekSum > 0 ? '+' : ''}${_tapSeekSum}s',
      align: forward ? const Alignment(0.65, 0) : const Alignment(-0.65, 0),
    );
    _tapSeekTimer?.cancel();
    _tapSeekTimer = Timer(
      const Duration(milliseconds: 900),
      () => _tapSeekSum = 0,
    );
  }

  void _onVDragStart(DragStartDetails d, double width) {
    if (_locked) return;
    _drag = d.localPosition.dx < width / 2 ? _Drag.brightness : _Drag.volume;
  }

  void _onVDragUpdate(DragUpdateDetails d, double height) {
    final delta = -d.delta.dy / (height * 0.6);
    if (_drag == _Drag.brightness) {
      _brightness = (_brightness + delta).clamp(0.0, 1.0);
      ScreenBrightness.instance.setApplicationScreenBrightness(_brightness);
      _hud(
        _brightness < 0.34
            ? Icons.brightness_low
            : _brightness < 0.67
            ? Icons.brightness_medium
            : Icons.brightness_high,
        '${(_brightness * 100).round()}%',
        level: _brightness,
        align: const Alignment(-0.7, 0),
        sticky: true,
      );
    } else if (_drag == _Drag.volume) {
      _setVolume(_volume + delta);
      _hud(
        _volume == 0
            ? Icons.volume_off
            : _volume < 0.5
            ? Icons.volume_down
            : Icons.volume_up,
        '${(_volume * 100).round()}%',
        level: _volume,
        align: const Alignment(0.7, 0),
        sticky: true,
      );
    }
  }

  void _onHDragStart(DragStartDetails d) {
    if (_locked || !_ready) return;
    _drag = _Drag.seek;
    _dragSeekStartMs = _player.state.position.inMilliseconds.toDouble();
    _dragSeekDeltaMs = 0;
  }

  void _onHDragUpdate(DragUpdateDetails d, double width) {
    if (_drag != _Drag.seek) return;
    // Full screen width = 90 seconds.
    _dragSeekDeltaMs += d.delta.dx / width * 90000;
    final total = _player.state.duration.inMilliseconds.toDouble();
    final target = (_dragSeekStartMs + _dragSeekDeltaMs).clamp(
      0.0,
      total > 0 ? total : 0.0,
    );
    final diff = ((target - _dragSeekStartMs) / 1000).round();
    _hud(
      diff >= 0 ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
      '${diff >= 0 ? '+' : '-'}${formatDuration(Duration(seconds: diff.abs()))}\n'
      '${formatDuration(Duration(milliseconds: target.toInt()))} / '
      '${formatDuration(_player.state.duration)}',
      sticky: true,
    );
  }

  void _onDragEnd() {
    if (_drag == _Drag.seek) {
      _seekTo(
        Duration(milliseconds: (_dragSeekStartMs + _dragSeekDeltaMs).round()),
      );
    }
    if (_drag == _Drag.brightness && AppSettings.instance.rememberBrightness) {
      AppSettings.instance.saveBrightness(_brightness);
    }
    _drag = _Drag.none;
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 500), _clearHud);
  }

  void _onLongPressStart() {
    if (_locked || !_player.state.playing) return;
    setState(() => _boosting = true);
    _player.setRate(2.0);
  }

  void _onLongPressEnd() {
    if (!_boosting) return;
    setState(() => _boosting = false);
    _player.setRate(_speed);
  }

  // ============================================================== sheets
  void _showSpeedSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Playback speed',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in [
                    0.25,
                    0.5,
                    0.75,
                    1.0,
                    1.25,
                    1.5,
                    1.75,
                    2.0,
                    3.0,
                  ])
                    ChoiceChip(
                      label: Text(s == 1.0 ? 'Normal' : '${s}x'),
                      selected: _speed == s,
                      onSelected: (_) {
                        setState(() => _speed = s);
                        _player.setRate(s);
                        Navigator.pop(ctx);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _trackName(dynamic t, int i) {
    final title = t.title as String?;
    final lang = t.language as String?;
    final parts = [
      if (title != null && title.isNotEmpty) title,
      if (lang != null && lang.isNotEmpty) lang.toUpperCase(),
    ];
    return parts.isEmpty ? 'Track ${i + 1}' : parts.join(' • ');
  }

  void _showTracksSheet() {
    final tracks = _player.state.tracks;
    final audio = tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    final subs = tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    final curA = _player.state.track.audio.id;
    final curS = _player.state.track.subtitle.id;
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        builder: (ctx, scroll) => ListView(
          controller: scroll,
          children: [
            const ListTile(
              title: Text(
                'Audio track',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            if (audio.isEmpty)
              const ListTile(dense: true, title: Text('Default')),
            for (var i = 0; i < audio.length; i++)
              ListTile(
                leading: Icon(
                  audio[i].id == curA
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(_trackName(audio[i], i)),
                onTap: () {
                  _player.setAudioTrack(audio[i]);
                  Navigator.pop(ctx);
                },
              ),
            const Divider(),
            const ListTile(
              title: Text(
                'Subtitles',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            ListTile(
              leading: Icon(
                curS == 'no' || subs.isEmpty
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
              ),
              title: const Text('Off'),
              onTap: () {
                _player.setSubtitleTrack(SubtitleTrack.no());
                Navigator.pop(ctx);
              },
            ),
            for (var i = 0; i < subs.length; i++)
              ListTile(
                leading: Icon(
                  subs[i].id == curS
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(_trackName(subs[i], i)),
                onTap: () {
                  _player.setSubtitleTrack(subs[i]);
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showQueue() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        builder: (ctx, scroll) => ListView.builder(
          controller: scroll,
          itemCount: widget.queue.length,
          itemBuilder: (_, i) => ListTile(
            selected: i == _index,
            leading: Icon(
              i == _index ? Icons.play_arrow : Icons.movie_outlined,
            ),
            title: Text(
              widget.queue[i].title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () {
              Navigator.pop(ctx);
              if (i != _index) _goTo(i);
            },
          ),
        ),
      ),
    );
  }

  // ============================================================= dispose
  @override
  void dispose() {
    _save();
    for (final t in [_saveTimer, _hideTimer, _hudTimer, _tapSeekTimer]) {
      t?.cancel();
    }
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    ScreenBrightness.instance.resetApplicationScreenBrightness();
    VolumeController.instance.showSystemUI = true;
    // The rest of the app stays portrait.
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    AppSettings.instance.applySystemUi();
    super.dispose();
  }

  // =============================================================== build
  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppSettings.instance.theme(Brightness.dark),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: LayoutBuilder(
          builder: (context, box) {
            return Stack(
              fit: StackFit.expand,
              children: [
                Video(
                  controller: _controller,
                  controls: NoVideoControls,
                  fit: _fit,
                ),
                if (_video.isAudio)
                  const Center(
                    child: Icon(
                      Icons.music_note,
                      size: 120,
                      color: Colors.white24,
                    ),
                  ),
                // Gestures only work on the video itself: while the controls
                // are showing, the title bar (top) and the seek bar / bottom
                // row are left out so touches there never seek, change the
                // volume or brightness, or toggle the controls.
                Positioned(
                  left: 0,
                  right: 0,
                  top: _controlsVisible && !_locked
                      ? MediaQuery.viewPaddingOf(context).top + _topBarHeight
                      : 0,
                  bottom: _controlsVisible && !_locked
                      ? MediaQuery.viewPaddingOf(context).bottom +
                            _bottomBarHeight
                      : 0,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggleControls,
                    onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
                    onDoubleTap: () => _onDoubleTap(box.maxWidth),
                    onVerticalDragStart: (d) => _onVDragStart(d, box.maxWidth),
                    onVerticalDragUpdate: (d) =>
                        _onVDragUpdate(d, box.maxHeight),
                    onVerticalDragEnd: (_) => _onDragEnd(),
                    onVerticalDragCancel: _onDragEnd,
                    onHorizontalDragStart: _onHDragStart,
                    onHorizontalDragUpdate: (d) =>
                        _onHDragUpdate(d, box.maxWidth),
                    onHorizontalDragEnd: (_) => _onDragEnd(),
                    onHorizontalDragCancel: _onDragEnd,
                    onLongPressStart: (_) => _onLongPressStart(),
                    onLongPressEnd: (_) => _onLongPressEnd(),
                  ),
                ),
                // Buffering spinner
                StreamBuilder<bool>(
                  stream: _player.stream.buffering,
                  builder: (_, snap) =>
                      _error == null && (!_ready || snap.data == true)
                      ? const IgnorePointer(
                          child: Center(
                            child: SizedBox(
                              width: 54,
                              height: 54,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                if (_error != null) _buildError(),
                if (_boosting)
                  const IgnorePointer(
                    child: SafeArea(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: EdgeInsets.only(top: 16),
                          child: _Pill(
                            icon: Icons.fast_forward_rounded,
                            text: '2x speed',
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_hudIcon != null || _hudText != null)
                  IgnorePointer(child: _buildHud()),
                if (_error == null)
                  IgnorePointer(
                    ignoring: !_controlsVisible,
                    child: AnimatedOpacity(
                      opacity: _controlsVisible ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      child: _locked ? _buildLocked() : _buildControls(),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildError() {
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.all(32),
      child: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, color: Colors.white70, size: 56),
            const SizedBox(height: 16),
            Text(
              _video.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Back'),
                  onPressed: () => Navigator.pop(context),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                  onPressed: _openCurrent,
                ),
                if (_hasNext)
                  FilledButton.icon(
                    icon: const Icon(Icons.skip_next),
                    label: const Text('Next video'),
                    onPressed: () => _goTo(_index + 1),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHud() {
    final vertical = _hudLevel != null;
    return Align(
      alignment: _hudAlign,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_hudIcon != null) Icon(_hudIcon, color: Colors.white, size: 30),
            if (vertical) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 120,
                width: 6,
                child: RotatedBox(
                  quarterTurns: -1,
                  child: LinearProgressIndicator(
                    value: _hudLevel,
                    borderRadius: BorderRadius.circular(3),
                    backgroundColor: Colors.white24,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (_hudText != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _hudText!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocked() {
    return SafeArea(
      child: Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: IconButton(
              iconSize: 28,
              tooltip: 'Unlock',
              icon: const Icon(Icons.lock, color: Colors.white),
              onPressed: () {
                setState(() => _locked = false);
                _hud(Icons.lock_open, 'Unlocked');
                _scheduleHide();
              },
            ),
          ),
        ),
      ),
    );
  }

  bool _toolsOpen = false;

  void _toggleTools() {
    setState(() => _toolsOpen = !_toolsOpen);
    if (_toolsOpen) {
      _hideTimer?.cancel();
    } else {
      _scheduleHide();
    }
  }

  /// Extra tools, hidden until "More" is tapped; they slide out to the
  /// right of the button.
  Widget _buildToolsRow() {
    final fitLabel = switch (_fit) {
      BoxFit.contain => 'Fit',
      BoxFit.cover => 'Crop',
      BoxFit.fill => 'Stretch',
      _ => 'Fit',
    };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          _ToolButton(
            icon: Icons.speed_rounded,
            label: _speed == 1.0 ? 'Speed' : '${_speed}x',
            active: _speed != 1.0,
            onTap: _showSpeedSheet,
          ),
          _ToolButton(
            icon: Icons.aspect_ratio_rounded,
            label: fitLabel,
            onTap: () {
              _cycleFit();
              setState(() {});
            },
          ),
          _ToolButton(
            icon: _muted || _volume == 0
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            label: _muted ? 'Unmute' : 'Mute',
            active: _muted,
            onTap: () {
              _toggleMute();
              setState(() {});
            },
          ),
          _ToolButton(
            icon: Icons.subtitles_outlined,
            label: 'Audio/Sub',
            onTap: _showTracksSheet,
          ),
          if (widget.queue.length > 1)
            _ToolButton(
              icon: Icons.playlist_play_rounded,
              label: '${_index + 1}/${widget.queue.length}',
              onTap: _showQueue,
            ),
          if (_video.isYouTube)
            _ToolButton(
              icon: Icons.high_quality_rounded,
              label: _hd ? 'HD' : 'SD',
              active: _hd,
              onTap: () {
                _save();
                setState(() => _hd = !_hd);
                _openCurrent();
              },
            ),
        ],
      ),
    );
  }

  Widget _buildControls() {
    const w = Colors.white;
    final accent = Theme.of(context).colorScheme.primary;
    // The shade is only paint: it must not swallow touches, so swipes and
    // double taps reach the gesture layer even while controls are shown
    // (MX Player style). Only the real buttons take touches.
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xCC000000),
                  Color(0x00000000),
                  Color(0x00000000),
                  Color(0xDD000000),
                ],
                stops: [0, 0.22, 0.62, 1],
              ),
            ),
          ),
        ),
        SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  // ------------------------------------------------- top bar
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back, color: w),
                          onPressed: () => Navigator.pop(context),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _video.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: w,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (widget.queue.length > 1 ||
                                  _video.author != null)
                                Text(
                                  [
                                    if (_video.author != null) _video.author!,
                                    if (widget.queue.length > 1)
                                      '${_index + 1} / ${widget.queue.length}',
                                  ].join('  •  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  // ----------------------------------------------- centre
                  AnimatedOpacity(
                    opacity: _toolsOpen ? 0 : 1,
                    duration: const Duration(milliseconds: 180),
                    child: IgnorePointer(
                      ignoring: _toolsOpen,
                      child: StreamBuilder<bool>(
                        stream: _player.stream.playing,
                        initialData: _player.state.playing,
                        builder: (_, snap) {
                          final playing = snap.data ?? false;
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (widget.queue.length > 1) ...[
                                _RoundButton(
                                  icon: Icons.skip_previous_rounded,
                                  size: 30,
                                  enabled: _hasPrev,
                                  onTap: () => _goTo(_index - 1),
                                ),
                                const SizedBox(width: 18),
                              ],
                              _RoundButton(
                                icon: Icons.replay_10_rounded,
                                size: 30,
                                onTap: () => _seekBy(-10),
                              ),
                              const SizedBox(width: 22),
                              _RoundButton(
                                icon: playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 48,
                                filled: true,
                                onTap: () {
                                  _player.playOrPause();
                                  _scheduleHide();
                                },
                              ),
                              const SizedBox(width: 22),
                              _RoundButton(
                                icon: Icons.forward_10_rounded,
                                size: 30,
                                onTap: () => _seekBy(10),
                              ),
                              if (widget.queue.length > 1) ...[
                                const SizedBox(width: 18),
                                _RoundButton(
                                  icon: Icons.skip_next_rounded,
                                  size: 30,
                                  enabled: _hasNext,
                                  onTap: () => _goTo(_index + 1),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  const Spacer(),
                  // ---------------------------------------------- seek bar
                  StreamBuilder<Duration>(
                    stream: _player.stream.position,
                    builder: (_, _) {
                      final total = _player.state.duration;
                      final maxMs = total.inMilliseconds > 0
                          ? total.inMilliseconds.toDouble()
                          : 1.0;
                      final pos =
                          (_sliderDragMs ??
                                  _player.state.position.inMilliseconds
                                      .toDouble())
                              .clamp(0.0, maxMs);
                      final buf = _player.state.buffer.inMilliseconds
                          .toDouble()
                          .clamp(0.0, maxMs);
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Text(
                                  formatDuration(
                                    Duration(milliseconds: pos.toInt()),
                                  ),
                                  style: const TextStyle(
                                    color: w,
                                    fontSize: 13,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  formatDuration(total),
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3.5,
                                overlayShape: SliderComponentShape.noOverlay,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 7,
                                ),
                                activeTrackColor: accent,
                                thumbColor: accent,
                                inactiveTrackColor: Colors.white24,
                                secondaryActiveTrackColor: Colors.white54,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 8,
                                ),
                                child: Slider(
                                  value: pos,
                                  secondaryTrackValue: buf,
                                  max: maxMs,
                                  onChangeStart: (_) => _hideTimer?.cancel(),
                                  onChanged: (v) =>
                                      setState(() => _sliderDragMs = v),
                                  onChangeEnd: (v) {
                                    _seekTo(Duration(milliseconds: v.toInt()));
                                    setState(() => _sliderDragMs = null);
                                    _scheduleHide();
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  // ----------------------------------------------- bottom
                  // Floating capsule: back + lock on the left, rotate on the right.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xB3101114),
                        borderRadius: BorderRadius.circular(36),
                        border: Border.all(color: Colors.white12),
                        boxShadow: const [
                          BoxShadow(color: Colors.black45, blurRadius: 18),
                        ],
                      ),
                      child: Row(
                        children: [
                          _BarIcon(
                            icon: Icons.arrow_back_ios_new_rounded,
                            tooltip: 'Back',
                            onTap: () => Navigator.pop(context),
                          ),
                          _BarIcon(
                            icon: Icons.lock_open_rounded,
                            tooltip: 'Lock screen',
                            onTap: () {
                              setState(() {
                                _locked = true;
                                _toolsOpen = false;
                              });
                              _hud(Icons.lock, 'Screen locked');
                              _scheduleHide();
                            },
                          ),
                          const Spacer(),
                          _BarIcon(
                            icon:
                                MediaQuery.of(context).orientation ==
                                    Orientation.landscape
                                ? Icons.fullscreen_exit_rounded
                                : Icons.fullscreen_rounded,
                            tooltip: 'Rotate',
                            onTap: _rotate,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              // "More" sits at the top-left, under the title; tools slide right.
              Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12, top: 76),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ExpandPill(open: _toolsOpen, onTap: _toggleTools),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.centerLeft,
                        child: _toolsOpen
                            ? ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.sizeOf(context).width - 150,
                                ),
                                child: Container(
                                  margin: const EdgeInsets.only(left: 8),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xCC15161A),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(color: Colors.white12),
                                  ),
                                  child: _buildToolsRow(),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ================================================================ widgets
class _RoundButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final bool filled;
  final bool enabled;
  final VoidCallback onTap;
  const _RoundButton({
    required this.icon,
    required this.onTap,
    this.size = 30,
    this.filled = false,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? Colors.white.withValues(alpha: 0.18) : Colors.transparent,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: EdgeInsets.all(filled ? 14 : 8),
          child: Icon(
            icon,
            size: size,
            color: enabled ? Colors.white : Colors.white30,
          ),
        ),
      ),
    );
  }
}

/// Plain icon button inside the bottom capsule.
class _BarIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _BarIcon({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: 24,
      padding: const EdgeInsets.all(9),
      constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
      icon: Icon(icon, color: Colors.white),
    );
  }
}

/// The big white play / pause button in the middle of the capsule.
class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: SizedBox(
        width: 62,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: active ? accent : Colors.white, size: 22),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? accent : Colors.white70,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExpandPill extends StatelessWidget {
  final bool open;
  final VoidCallback onTap;
  const _ExpandPill({required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: 0.14),
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              open ? Icons.close_rounded : Icons.tune_rounded,
              color: Colors.white,
              size: 18,
            ),
            const SizedBox(width: 6),
            Text(
              open ? 'Close' : 'More',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Pill({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Colors.white, size: 18),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(color: Colors.white)),
      ],
    ),
  );
}
