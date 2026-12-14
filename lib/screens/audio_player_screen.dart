import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:volume_controller/volume_controller.dart';

import '../models/video_item.dart';
import '../services/player_open.dart';
import '../services/settings.dart';
import '../services/storage.dart';
import '../services/video_library.dart';
import '../services/youtube_service.dart';
import '../utils/format.dart';
import '../widgets/ui.dart';
import '../widgets/video_tile.dart';
import 'youtube_player_screen.dart';

enum _Repeat { off, all, one }

/// Music player for phone audio files and YouTube (audio only).
class AudioPlayerScreen extends StatefulWidget {
  final List<VideoItem> queue;
  final int startIndex;
  const AudioPlayerScreen({
    super.key,
    required this.queue,
    this.startIndex = 0,
  });

  @override
  State<AudioPlayerScreen> createState() => _AudioPlayerScreenState();
}

class _AudioPlayerScreenState extends State<AudioPlayerScreen> {
  final Player _player = Player();
  final List<StreamSubscription> _subs = [];
  Timer? _saveTimer;

  late List<VideoItem> _queue = List.of(widget.queue);
  late int _index = widget.startIndex;
  VideoItem get _item => _queue[_index];

  bool _ready = false;
  bool _completing = false;
  bool _shuffle = false;
  _Repeat _repeat = _Repeat.off;
  double _speed = 1.0;
  double _volume = 0.5;
  bool _muted = false;
  double? _dragMs;

  @override
  void initState() {
    super.initState();
    VolumeController.instance.showSystemUI = false;
    VolumeController.instance.getVolume().then((v) {
      if (mounted) setState(() => _volume = v);
    });
    _subs.add(
      _player.stream.completed.listen((d) {
        if (d) _onCompleted();
      }),
    );
    _subs.add(
      _player.stream.error.listen((e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('Playback error: $e')));
        }
      }),
    );
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _save());
    _open();
  }

  Future<void> _open() async {
    setState(() => _ready = false);
    final v = _item;
    String? url;
    try {
      url = v.isYouTube
          ? await YouTubeService.audioUrl(v.youtubeId!)
          : await VideoLibrary.resolvePath(v);
    } catch (e) {
      debugPrint('[Audio] open failed: $e');
      if (mounted && v.isYouTube) {
        // Direct stream blocked: hand over to the official player's
        // audio mode, which plays it fine.
        final yt = _queue.where((x) => x.isYouTube).toList();
        Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => YouTubePlayerScreen(
              queue: yt, startIndex: yt.indexOf(v), audioOnly: true),
        ));
        return;
      }
      if (mounted) {
        showToast(context, e.toString().replaceFirst('Exception: ', ''));
      }
    }
    if (url == null) {
      if (mounted) setState(() => _ready = true);
      return;
    }
    final resume = resumePoint(
      Storage.instance.positionOf(v.id),
      v.durationSec,
    );
    await openAt(_player, Media(url), resume);
    await _player.setRate(_speed);
    await _player.play();
    await ensureAt(_player, resume);
    final total = _player.state.duration;
    await Storage.instance.addToHistory(
      v.copyWith(
        path: v.isYouTube ? null : url,
        durationSec: total.inSeconds > 0 ? total.inSeconds : v.durationSec,
      ),
    );
    _completing = false;
    if (mounted) setState(() => _ready = true);
  }

  void _save() {
    if (!_ready) return;
    Storage.instance.savePosition(
      _item.id,
      _player.state.position,
      _player.state.duration,
    );
  }

  Future<void> _onCompleted() async {
    if (_completing) return;
    _completing = true;
    await Storage.instance.savePosition(
      _item.id,
      _player.state.duration,
      _player.state.duration,
    );
    if (_repeat == _Repeat.one) {
      _go(_index);
    } else if (_index < _queue.length - 1 &&
        AppSettings.instance.autoPlayNext) {
      _go(_index + 1);
    } else if (_repeat == _Repeat.all) {
      _go(0);
    }
  }

  void _go(int i) {
    if (i < 0 || i >= _queue.length) return;
    _save();
    setState(() => _index = i);
    _open();
  }

  void _seekBy(int s) {
    final max = _player.state.duration;
    var t = _player.state.position + Duration(seconds: s);
    if (t < Duration.zero) t = Duration.zero;
    if (max > Duration.zero && t > max) t = max;
    _player.seek(t);
  }

  void _toggleShuffle() {
    setState(() {
      _shuffle = !_shuffle;
      final current = _item;
      if (_shuffle) {
        final rest = List.of(_queue)..removeAt(_index);
        rest.shuffle(Random());
        _queue = [current, ...rest];
        _index = 0;
      } else {
        _queue = List.of(widget.queue);
        _index = _queue.indexWhere((e) => e.id == current.id);
      }
    });
  }

  Future<void> _setVolume(double v) async {
    setState(() {
      _volume = v.clamp(0.0, 1.0);
      if (_muted && _volume > 0) {
        _muted = false;
        _player.setVolume(100);
      }
    });
    await VolumeController.instance.setVolume(_volume);
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _player.setVolume(_muted ? 0 : 100);
  }

  @override
  void dispose() {
    _save();
    _saveTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    VolumeController.instance.showSystemUI = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final scheme = t.colorScheme;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(
                scheme.primary.withValues(alpha: 0.35),
                scheme.surface,
              ),
              scheme.surface,
            ],
            stops: const [0, 0.65],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // top bar
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 30,
                      ),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            _item.isYouTube
                                ? 'PLAYING FROM YOUTUBE'
                                : 'NOW PLAYING',
                            style: t.textTheme.labelSmall?.copyWith(
                              letterSpacing: 1.4,
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (_queue.length > 1)
                            Text(
                              '${_index + 1} of ${_queue.length}',
                              style: t.textTheme.labelMedium,
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Queue',
                      icon: const Icon(Icons.queue_music_rounded),
                      onPressed: _showQueue,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    children: [
                      const Spacer(),
                      // Artwork
                      AspectRatio(
                        aspectRatio: 1,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(28),
                            gradient: LinearGradient(
                              colors: [
                                scheme.primary,
                                Color.lerp(scheme.primary, Colors.black, 0.55)!,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: scheme.primary.withValues(alpha: 0.35),
                                blurRadius: 40,
                                offset: const Offset(0, 16),
                              ),
                            ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: _item.thumbUrl != null
                              ? Image.network(
                                  _item.thumbUrl!.replaceAll(
                                    'mqdefault',
                                    'hqdefault',
                                  ),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => _artIcon(),
                                )
                              : _artIcon(),
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (_item.author != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      _item.author!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.textTheme.bodyMedium?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Add to playlist',
                            icon: const Icon(Icons.playlist_add_rounded),
                            onPressed: () => showAddToPlaylist(context, _item),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Seek bar
                      StreamBuilder<Duration>(
                        stream: _player.stream.position,
                        builder: (_, _) {
                          final total = _player.state.duration;
                          final maxMs = max(
                            total.inMilliseconds.toDouble(),
                            1.0,
                          );
                          final val =
                              (_dragMs ??
                                      _player.state.position.inMilliseconds
                                          .toDouble())
                                  .clamp(0.0, maxMs);
                          final small = t.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          );
                          return Column(
                            children: [
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 5,
                                  overlayShape: SliderComponentShape.noOverlay,
                                  thumbShape: const RoundSliderThumbShape(
                                    enabledThumbRadius: 7,
                                  ),
                                ),
                                child: Slider(
                                  value: val,
                                  max: maxMs,
                                  onChanged: (v) => setState(() => _dragMs = v),
                                  onChangeEnd: (v) {
                                    _player.seek(
                                      Duration(milliseconds: v.toInt()),
                                    );
                                    setState(() => _dragMs = null);
                                  },
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    formatDuration(
                                      Duration(milliseconds: val.toInt()),
                                    ),
                                    style: small,
                                  ),
                                  Text(formatDuration(total), style: small),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      // Main buttons
                      StreamBuilder<bool>(
                        stream: _player.stream.playing,
                        initialData: _player.state.playing,
                        builder: (_, snap) => Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              tooltip: 'Shuffle',
                              icon: Icon(
                                Icons.shuffle_rounded,
                                color: _shuffle ? scheme.primary : null,
                              ),
                              onPressed: _toggleShuffle,
                            ),
                            IconButton(
                              iconSize: 40,
                              icon: const Icon(Icons.skip_previous_rounded),
                              onPressed: () {
                                // Restart if >3s in, else previous track.
                                if (_player.state.position.inSeconds > 3 ||
                                    _index == 0) {
                                  _player.seek(Duration.zero);
                                } else {
                                  _go(_index - 1);
                                }
                              },
                            ),
                            SizedBox(
                              width: 78,
                              height: 78,
                              child: _ready
                                  ? Material(
                                      color: scheme.primary,
                                      shape: const CircleBorder(),
                                      elevation: 6,
                                      shadowColor: scheme.primary,
                                      child: InkWell(
                                        customBorder: const CircleBorder(),
                                        onTap: _player.playOrPause,
                                        child: Icon(
                                          snap.data == true
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                          size: 44,
                                          color: scheme.onPrimary,
                                        ),
                                      ),
                                    )
                                  : const Padding(
                                      padding: EdgeInsets.all(18),
                                      child: CircularProgressIndicator(),
                                    ),
                            ),
                            IconButton(
                              iconSize: 40,
                              icon: const Icon(Icons.skip_next_rounded),
                              onPressed: _index < _queue.length - 1
                                  ? () => _go(_index + 1)
                                  : null,
                            ),
                            IconButton(
                              tooltip: 'Repeat',
                              icon: Icon(
                                _repeat == _Repeat.one
                                    ? Icons.repeat_one_rounded
                                    : Icons.repeat_rounded,
                                color: _repeat == _Repeat.off
                                    ? null
                                    : scheme.primary,
                              ),
                              onPressed: () => setState(
                                () => _repeat =
                                    _Repeat.values[(_repeat.index + 1) %
                                        _Repeat.values.length],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      // -10 / speed / +10 / volume
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.replay_10_rounded),
                            onPressed: () => _seekBy(-10),
                          ),
                          PopupMenuButton<double>(
                            tooltip: 'Speed',
                            onSelected: (s) {
                              setState(() => _speed = s);
                              _player.setRate(s);
                            },
                            itemBuilder: (_) => [
                              for (final s in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                                PopupMenuItem(value: s, child: Text('${s}x')),
                            ],
                            child: Tag('${_speed}x', icon: Icons.speed_rounded),
                          ),
                          IconButton(
                            icon: const Icon(Icons.forward_10_rounded),
                            onPressed: () => _seekBy(10),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(
                              _muted || _volume == 0
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_down_rounded,
                            ),
                            onPressed: _toggleMute,
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                overlayShape: SliderComponentShape.noOverlay,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 6,
                                ),
                              ),
                              child: Slider(
                                value: _muted ? 0 : _volume,
                                onChanged: _setVolume,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _artIcon() => const Center(
    child: Icon(Icons.music_note_rounded, size: 120, color: Colors.white),
  );

  void _showQueue() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (ctx, scroll) => ListView.builder(
          controller: scroll,
          itemCount: _queue.length,
          itemBuilder: (_, i) => ListTile(
            selected: i == _index,
            leading: Icon(
              i == _index ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
            ),
            title: Text(
              _queue[i].title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () {
              Navigator.pop(ctx);
              _go(i);
            },
          ),
        ),
      ),
    );
  }
}
