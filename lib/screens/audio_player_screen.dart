import 'dart:math';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:volume_controller/volume_controller.dart';

import '../widgets/art_image.dart';
import '../widgets/equalizer_sheet.dart';
import '../models/video_item.dart';
import '../services/equalizer.dart';
import '../services/music_controller.dart';
import '../utils/format.dart';
import '../widgets/ui.dart';
import '../widgets/video_tile.dart';
import 'youtube_player_screen.dart';

/// Full-screen music player. The music itself lives in [MusicController],
/// so leaving this screen keeps it playing (mini player at the bottom).
class AudioPlayerScreen extends StatefulWidget {
  /// Songs to play. Empty: just show what is already playing.
  final List<VideoItem> queue;
  final int startIndex;
  const AudioPlayerScreen({
    super.key,
    required this.queue,
    this.startIndex = 0,
  });

  /// Opens the player for the song that is already playing.
  const AudioPlayerScreen.current({super.key})
    : queue = const [],
      startIndex = 0;

  @override
  State<AudioPlayerScreen> createState() => _AudioPlayerScreenState();
}

class _AudioPlayerScreenState extends State<AudioPlayerScreen> {
  final MusicController _c = MusicController.instance;
  Player get _player => _c.player;
  late VideoItem _last;
  VideoItem get _item => _c.item ?? _last;
  List<VideoItem> get _queue => _c.queue;
  int get _index => _c.index;
  bool get _ready => _c.ready;
  bool get _shuffle => _c.shuffle;
  double get _speed => _c.speed;
  bool get _muted => _c.muted;

  double _volume = 0.5;
  double? _dragMs;
  bool _toolsOpen = false;

  @override
  void initState() {
    super.initState();
    _last = widget.queue.isNotEmpty
        ? widget.queue[widget.startIndex]
        : _c.item!;
    VolumeController.instance.showSystemUI = false;
    VolumeController.instance.getVolume().then((v) {
      if (mounted) setState(() => _volume = v);
    });
    _c.onYouTubeBlocked = _openOfficialPlayer;
    _c.addListener(_onChange);
    _c.message.addListener(_onMessage);
    if (widget.queue.isNotEmpty) {
      _c.start(widget.queue, widget.startIndex);
    }
  }

  void _onChange() {
    if (!mounted) return;
    if (_c.item != null) _last = _c.item!;
    setState(() {});
  }

  void _onMessage() {
    final m = _c.message.value;
    if (m != null && mounted) {
      showToast(context, m);
      _c.message.value = null;
    }
  }

  /// Direct stream blocked: hand over to the official player's audio mode.
  void _openOfficialPlayer(VideoItem v, List<VideoItem> yt) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => YouTubePlayerScreen(
          queue: yt,
          startIndex: max(0, yt.indexWhere((e) => e.id == v.id)),
          audioOnly: true,
        ),
      ),
    );
  }

  void _go(int i) => _c.go(i);
  void _seekBy(int s) => _c.seekBy(s);
  void _toggleShuffle() => _c.toggleShuffle();
  void _toggleMute() => _c.toggleMute();

  Future<void> _setVolume(double v) async {
    setState(() => _volume = v.clamp(0.0, 1.0));
    if (_volume > 0) _c.unmute();
    await VolumeController.instance.setVolume(_volume);
  }

  @override
  void dispose() {
    _c.save();
    _c.removeListener(_onChange);
    _c.message.removeListener(_onMessage);
    if (_c.onYouTubeBlocked == _openOfficialPlayer) _c.onYouTubeBlocked = null;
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
              // "More" at the top; sound, speed etc. slide to the right
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
                child: Row(
                  children: [
                    _MorePill(
                      open: _toolsOpen,
                      onTap: () => setState(() => _toolsOpen = !_toolsOpen),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: AnimatedSize(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.centerLeft,
                          child: _toolsOpen
                              ? _buildTools(scheme)
                              : const SizedBox(height: 52),
                        ),
                      ),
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
                              ? ArtImage(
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
                              onPressed: _c.previous,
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
                                        onTap: _c.playOrPause,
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
                                _c.repeat == MusicRepeat.one
                                    ? Icons.repeat_one_rounded
                                    : Icons.repeat_rounded,
                                color: _c.repeat == MusicRepeat.off
                                    ? null
                                    : scheme.primary,
                              ),
                              onPressed: _c.cycleRepeat,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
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

  Widget _buildTools(ColorScheme scheme) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(left: 6),
      child: Row(
        children: [
          _AudioTool(
            icon: _muted || _volume == 0
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            label: _muted ? 'Unmute' : 'Sound',
            active: _muted,
            onTap: _toggleMute,
          ),
          SizedBox(
            width: 120,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              ),
              child: Slider(value: _muted ? 0 : _volume, onChanged: _setVolume),
            ),
          ),
          const SizedBox(width: 6),
          PopupMenuButton<double>(
            tooltip: 'Speed',
            onSelected: _c.setSpeed,
            itemBuilder: (_) => [
              for (final s in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                PopupMenuItem(value: s, child: Text('${s}x')),
            ],
            child: _AudioTool(
              icon: Icons.speed_rounded,
              label: _speed == 1.0 ? 'Speed' : '${_speed}x',
              active: _speed != 1.0,
            ),
          ),
          ListenableBuilder(
            listenable: Equalizer.instance,
            builder: (_, _) => _AudioTool(
              icon: Icons.equalizer_rounded,
              label: 'EQ',
              active: Equalizer.instance.enabled && !Equalizer.instance.isFlat,
              onTap: () => showEqualizer(context),
            ),
          ),
          _AudioTool(
            icon: Icons.replay_10_rounded,
            label: '-10s',
            onTap: () => _seekBy(-10),
          ),
          _AudioTool(
            icon: Icons.forward_10_rounded,
            label: '+10s',
            onTap: () => _seekBy(10),
          ),
          _AudioTool(
            icon: Icons.queue_music_rounded,
            label: 'Queue',
            onTap: _showQueue,
          ),
        ],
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

class _MorePill extends StatelessWidget {
  final bool open;
  final VoidCallback onTap;
  const _MorePill({required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Material(
      color: open ? s.primary : s.primaryContainer,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                open ? Icons.close_rounded : Icons.tune_rounded,
                size: 18,
                color: open ? s.onPrimary : s.onPrimaryContainer,
              ),
              const SizedBox(width: 6),
              Text(
                open ? 'Close' : 'More',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: open ? s.onPrimary : s.onPrimaryContainer,
                ),
              ),
              AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: const Duration(milliseconds: 220),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: open ? s.onPrimary : s.onPrimaryContainer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AudioTool extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  const _AudioTool({
    required this.icon,
    required this.label,
    this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final c = active ? s.primary : s.onSurface;
    final body = SizedBox(
      width: 58,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: c, size: 22),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: active ? s.primary : s.onSurfaceVariant,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
    return onTap == null
        ? body
        : InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: body,
          );
  }
}
