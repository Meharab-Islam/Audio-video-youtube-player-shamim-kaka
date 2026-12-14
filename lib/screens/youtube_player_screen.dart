import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../models/video_item.dart';
import '../services/music_controller.dart';
import '../services/download_manager.dart';
import '../services/settings.dart';
import '../services/storage.dart';
import '../services/youtube_service.dart';
import '../utils/format.dart';
import '../widgets/ui.dart';
import '../widgets/video_tile.dart';
import 'downloads_screen.dart';

/// YouTube watch page built on YouTube's official embedded player
/// (IFrame API) with YouTube's own controls. Player on top, details and
/// related videos below; the full screen button turns the phone sideways.
class YouTubePlayerScreen extends StatefulWidget {
  final List<VideoItem> queue;
  final int startIndex;

  /// Start in audio mode: the official player keeps playing, the video is
  /// covered by artwork and simple music controls.
  final bool audioOnly;
  const YouTubePlayerScreen({
    super.key,
    required this.queue,
    this.startIndex = 0,
    this.audioOnly = false,
  });

  @override
  State<YouTubePlayerScreen> createState() => _YouTubePlayerScreenState();
}

class _YouTubePlayerScreenState extends State<YouTubePlayerScreen> {
  late final YoutubePlayerController _yt = YoutubePlayerController(
    params: const YoutubePlayerParams(
      showControls: true,
      showFullscreenButton: true,
      strictRelatedVideos: true,
      playsInline: true,
      // YouTube requires embeds to identify the app (HTTP Referer),
      // otherwise many videos fail with error 152/153.
      origin: 'https://com.shamim.video_player_app',
    ),
  );
  final List<StreamSubscription> _subs = [];
  Timer? _saveTimer;

  late final List<VideoItem> _queue = List.of(widget.queue);
  late int _index = widget.startIndex;
  VideoItem get _video => _queue[_index];
  bool get _hasNext => _index < _queue.length - 1;

  late bool _audioOnly = widget.audioOnly;
  final ValueNotifier<Duration> _posN = ValueNotifier(Duration.zero);
  PlayerState _state = PlayerState.unknown;
  Duration _pos = Duration.zero;
  Duration _total = Duration.zero;
  bool _started = false;
  String? _error;

  // details + related
  final ScrollController _scroll = ScrollController();
  List<VideoItem> _related = [];
  String? _info;
  bool _relLoading = false;
  bool _relMore = false;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    MusicController.instance.pause(); // video takes over the sound
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _yt.setFullScreenListener(_setFullScreen);
    _hookFullScreenButton();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
        _loadMoreRelated();
      }
    });
    _subs
      ..add(_yt.stream.listen(_onValue))
      ..add(
        _yt.videoStateStream.listen((s) {
          _pos = s.position;
          _posN.value = s.position;
        }),
      );
    _saveTimer = Timer.periodic(const Duration(seconds: 4), (_) => _save());
    _load();
  }

  @override
  void dispose() {
    _save();
    _saveTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _yt.close();
    _scroll.dispose();
    _posN.dispose();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    AppSettings.instance.applySystemUi();
    super.dispose();
  }

  // ------------------------------------------------------------ playback
  bool _full = false;

  /// The embed's own full screen button asks the Android WebView for a
  /// "custom view". We turn that request into our own landscape mode
  /// (and back), keeping the player in place.
  void _hookFullScreenButton() {
    final p = _yt.webViewController.platform;
    if (p is AndroidWebViewController) {
      p.setCustomWidgetCallbacks(
        onShowCustomWidget: (_, onHidden) {
          final wasPlaying = _state == PlayerState.playing;
          onHidden();
          _setFullScreen(!_full);
          // Leaving the web full screen pauses the video; keep it going.
          if (wasPlaying) {
            Future.delayed(
              const Duration(milliseconds: 400),
              () => _yt.playVideo(),
            );
          }
        },
        onHideCustomWidget: () {},
      );
    }
  }

  void _setFullScreen(bool full) {
    _full = full;
    SystemChrome.setPreferredOrientations(
      full
          ? [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : [DeviceOrientation.portraitUp],
    );
    if (full) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      AppSettings.instance.applySystemUi();
    }
  }

  Future<void> _load() async {
    final v = _video;
    final saved = Storage.instance.positionOf(v.id);
    final resume =
        saved > const Duration(seconds: 3) &&
            (v.durationSec == 0 || saved < Duration(seconds: v.durationSec - 5))
        ? saved
        : Duration.zero;
    setState(() {
      _error = null;
      _started = false;
      _pos = resume;
      _total = Duration(seconds: v.durationSec);
    });
    await _yt.loadVideoById(
      videoId: v.youtubeId!,
      startSeconds: resume.inMilliseconds / 1000,
    );
    _loadDetails(v);
    await Storage.instance.addToHistory(v);
    if (resume > Duration.zero && mounted) {
      showToast(
        context,
        'Resumed from ${formatDuration(resume)}',
        action: SnackBarAction(
          label: 'Start over',
          onPressed: () => _yt.seekTo(seconds: 0, allowSeekAhead: true),
        ),
      );
    }
  }

  void _onValue(YoutubePlayerValue v) {
    if (!mounted) return;
    final prev = _state;
    if (v.playerState != _state) setState(() => _state = v.playerState);
    if (v.metaData.duration > Duration.zero) _total = v.metaData.duration;
    if (v.error != YoutubeError.none && v.error != YoutubeError.unknown) {
      debugPrint('[YTPlayer] error ${v.error} (${v.error.code})');
      setState(() => _error = _errorText(v.error));
    }
    if (_state == PlayerState.playing && !_started) _started = true;
    if (_state == PlayerState.ended && prev != PlayerState.ended) _onEnded();
  }

  String _errorText(YoutubeError e) => switch (e) {
    YoutubeError.notEmbeddable ||
    YoutubeError.sameAsNotEmbeddable ||
    YoutubeError.sameAsNotEmbeddable2 =>
      'The owner of this video does not allow it to play outside YouTube. '
          'It can only be played in the YouTube app.',
    YoutubeError.videoNotFound || YoutubeError.cannotFindVideo =>
      'This video was not found or has been made private.',
    _ => 'This video cannot be played ($e).',
  };

  void _save() {
    if (!_started || _total == Duration.zero) return;
    Storage.instance.savePosition(_video.id, _pos, _total);
  }

  Future<void> _onEnded() async {
    await Storage.instance.savePosition(_video.id, _total, _total);
    if (!AppSettings.instance.autoPlayNext) return;
    if (_hasNext) {
      _goTo(_index + 1);
    } else if (_related.isNotEmpty) {
      _playRelated(_related.first);
    }
  }

  void _goTo(int i) {
    if (i < 0 || i >= _queue.length) return;
    _save();
    setState(() => _index = i);
    _load();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _playRelated(VideoItem v) {
    _queue.insert(_index + 1, v);
    _goTo(_index + 1);
  }

  void _skipNext() {
    if (_hasNext) {
      _goTo(_index + 1);
    } else if (_related.isNotEmpty) {
      _playRelated(_related.first);
    }
  }

  // ------------------------------------------------------- related videos
  Future<void> _loadDetails(VideoItem v) async {
    final token = ++_token;
    setState(() {
      _related = [];
      _info = null;
      _relLoading = true;
    });
    try {
      final (info, related) = await YouTubeService.details(v.youtubeId!);
      if (!mounted || token != _token) return;
      setState(() {
        _info = info;
        _related = related.where((r) => r.id != v.id).toList();
      });
    } catch (e) {
      debugPrint('[YTPlayer] related failed: $e');
    } finally {
      if (mounted && token == _token) setState(() => _relLoading = false);
    }
  }

  Future<void> _loadMoreRelated() async {
    if (_relMore || _relLoading || _related.isEmpty) return;
    _relMore = true;
    final token = _token;
    try {
      final more = await YouTubeService.moreRelated();
      if (mounted && token == _token && more.isNotEmpty) {
        final ids = _related.map((e) => e.id).toSet();
        setState(
          () => _related = [
            ..._related,
            ...more.where((m) => !ids.contains(m.id)),
          ],
        );
      }
    } catch (_) {
    } finally {
      _relMore = false;
    }
  }

  void _download(VideoItem v, {required bool audio}) {
    DownloadManager.instance.start(v, audioOnly: audio);
    showToast(
      context,
      audio ? 'Audio download started' : 'Video download started',
      action: SnackBarAction(
        label: 'View',
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const DownloadsScreen())),
      ),
    );
  }

  // =============================================================== build
  @override
  Widget build(BuildContext context) {
    return OrientationBuilder(
      builder: (context, orientation) {
        final full = orientation == Orientation.landscape;
        final size = MediaQuery.sizeOf(context);
        return PopScope(
          canPop: !full,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _setFullScreen(false);
          },
          child: Scaffold(
            backgroundColor: full ? Colors.black : null,
            body: Column(
              children: [
                // Child 0 stays the player so the web view is never rebuilt.
                Container(
                  color: Colors.black,
                  padding: EdgeInsets.only(
                    top: full ? 0 : MediaQuery.paddingOf(context).top,
                  ),
                  child: SizedBox(
                    width: size.width,
                    height: full ? size.height : size.width * 9 / 16,
                    child: LayoutBuilder(
                      builder: (context, box) {
                        // The web view is drawn above Flutter widgets on some
                        // phones, so instead of covering it we shrink it to a
                        // pixel while the audio cover / error view is shown.
                        final hidden = _error != null || (_audioOnly && !full);
                        return Stack(
                          children: [
                            if (_error != null)
                              Positioned.fill(child: _buildError())
                            else if (_audioOnly && !full)
                              Positioned.fill(child: _buildAudioCover()),
                            Positioned(
                              // Key keeps the same web view when siblings change.
                              key: const ValueKey('yt-player'),
                              left: 0,
                              top: 0,
                              width: hidden ? 1 : box.maxWidth,
                              height: hidden ? 1 : box.maxHeight,
                              child: YoutubePlayer(
                                controller: _yt,
                                aspectRatio: 16 / 9,
                                backgroundColor: Colors.black,
                                enableFullScreenOnVerticalDrag: false,
                                autoFullScreen: false,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                if (!full) Expanded(child: _buildWatchPage()),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Artwork + music controls shown over the player in audio mode.
  Widget _buildAudioCover() {
    final s = Theme.of(context).colorScheme;
    final art = _video.thumbUrl;
    final playing = _state == PlayerState.playing;
    final busy =
        _state == PlayerState.buffering || _state == PlayerState.unknown;
    return Container(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (art != null)
            Opacity(
              opacity: 0.35,
              child: Image.network(
                art,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  s.primary.withValues(alpha: 0.35),
                  Colors.black.withValues(alpha: 0.85),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
            child: Column(
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 72,
                      height: 72,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: _video.thumbUrl != null
                            ? Image.network(
                                _video.thumbUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => _artFallback(s),
                              )
                            : _artFallback(s),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.headphones_rounded,
                                size: 14,
                                color: s.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'AUDIO MODE',
                                style: TextStyle(
                                  color: s.primary,
                                  fontSize: 11,
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _video.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              height: 1.25,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _audioBtn(Icons.replay_10_rounded, () => _seekBy(-10)),
                    const SizedBox(width: 18),
                    SizedBox(
                      width: 60,
                      height: 60,
                      child: Material(
                        color: s.primary,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () =>
                              playing ? _yt.pauseVideo() : _yt.playVideo(),
                          child: busy && _started
                              ? Padding(
                                  padding: const EdgeInsets.all(18),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: s.onPrimary,
                                  ),
                                )
                              : Icon(
                                  playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 36,
                                  color: s.onPrimary,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    _audioBtn(Icons.forward_10_rounded, () => _seekBy(10)),
                    const SizedBox(width: 6),
                    _audioBtn(
                      Icons.skip_next_rounded,
                      (_hasNext || _related.isNotEmpty) ? _skipNext : null,
                    ),
                  ],
                ),
                const Spacer(),
                ValueListenableBuilder<Duration>(
                  valueListenable: _posN,
                  builder: (_, pos, _) {
                    final total = _total.inMilliseconds;
                    final v = total > 0
                        ? (pos.inMilliseconds / total).clamp(0.0, 1.0)
                        : 0.0;
                    const small = TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                    );
                    return Row(
                      children: [
                        Text(formatDuration(pos), style: small),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              overlayShape: SliderComponentShape.noOverlay,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 5,
                              ),
                              inactiveTrackColor: Colors.white24,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: Slider(
                                value: v,
                                onChanged: total > 0
                                    ? (x) => _seekTo(
                                        Duration(
                                          milliseconds: (x * total).round(),
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                        Text(formatDuration(_total), style: small),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _artFallback(ColorScheme s) => Container(
    color: s.primary,
    child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 40),
  );

  Widget _audioBtn(IconData icon, VoidCallback? onTap) => IconButton(
    icon: Icon(
      icon,
      color: onTap == null ? Colors.white30 : Colors.white,
      size: 28,
    ),
    onPressed: onTap,
  );

  void _seekBy(int sec) => _seekTo(_pos + Duration(seconds: sec));

  void _seekTo(Duration d) {
    if (d < Duration.zero) d = Duration.zero;
    if (_total > Duration.zero && d > _total) d = _total;
    _pos = d;
    _posN.value = d;
    _yt.seekTo(seconds: d.inMilliseconds / 1000, allowSeekAhead: true);
  }

  Widget _buildError() => Container(
    color: Colors.black,
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.block_rounded, color: Colors.white70, size: 34),
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white38),
                  ),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                  onPressed: _load,
                ),
                if (_hasNext || _related.isNotEmpty)
                  FilledButton.icon(
                    icon: const Icon(Icons.skip_next_rounded),
                    label: const Text('Next video'),
                    onPressed: _skipNext,
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildWatchPage() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final v = _video;
    // Show only the next few queue items; related videos come after.
    final upNextQueue = _queue.sublist(_index + 1).take(3).toList();
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    v.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  onPressed: () => Navigator.maybePop(context),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              _info ?? (_relLoading ? 'Loading…' : ''),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        if (v.author != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: scheme.primaryContainer,
                    child: Text(
                      v.author!.characters.first.toUpperCase(),
                      style: TextStyle(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      v.author!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Row(
              children: [
                PillButton(
                  icon: _audioOnly
                      ? Icons.smart_display_rounded
                      : Icons.headphones_rounded,
                  label: _audioOnly ? 'Show video' : 'Audio only',
                  selected: _audioOnly,
                  onTap: () => setState(() => _audioOnly = !_audioOnly),
                ),
                PillButton(
                  icon: Icons.download_rounded,
                  label: 'Download',
                  onTap: () => _download(v, audio: false),
                ),
                PillButton(
                  icon: Icons.music_note_rounded,
                  label: 'Audio download',
                  onTap: () => _download(v, audio: true),
                ),
                PillButton(
                  icon: Icons.playlist_add_rounded,
                  label: 'Save',
                  onTap: () => showAddToPlaylist(context, v),
                ),
                PillButton(
                  icon: Icons.skip_next_rounded,
                  label: 'Next',
                  onTap: (_hasNext || _related.isNotEmpty) ? _skipNext : null,
                ),
              ],
            ),
          ),
        ),
        if (upNextQueue.isNotEmpty) ...[
          const SliverToBoxAdapter(child: SectionHeader('From your queue')),
          SliverList.builder(
            itemCount: upNextQueue.length,
            itemBuilder: (_, i) => _RelatedTile(
              video: upNextQueue[i],
              onTap: () => _goTo(_index + 1 + i),
              onDownload: () => _download(upNextQueue[i], audio: false),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SectionHeader('Up next')),
        if (_related.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: _relLoading
                    ? const CircularProgressIndicator()
                    : Text(
                        'No related videos found',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: _related.length,
            itemBuilder: (_, i) {
              final r = _related[i];
              return _RelatedTile(
                video: r,
                onTap: () => _playRelated(r),
                onPlayNext: () {
                  _queue.insert(_index + 1, r);
                  setState(() {});
                  showToast(context, 'Added to the queue as the next video');
                },
                onDownload: () => _download(r, audio: false),
              );
            },
          ),
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24),
        ),
      ],
    );
  }
}

/// A YouTube-style list row: big 16:9 thumbnail, title, channel.
class _RelatedTile extends StatelessWidget {
  final VideoItem video;
  final VoidCallback onTap;
  final VoidCallback? onPlayNext;
  final VoidCallback onDownload;
  const _RelatedTile({
    required this.video,
    required this.onTap,
    required this.onDownload,
    this.onPlayNext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VideoThumb(video: video, width: 160, height: 90),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                  if (video.author != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        video.author!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              onSelected: (a) {
                switch (a) {
                  case 'next':
                    onPlayNext?.call();
                  case 'playlist':
                    showAddToPlaylist(context, video);
                  case 'dl':
                    onDownload();
                }
              },
              itemBuilder: (_) => [
                if (onPlayNext != null)
                  const PopupMenuItem(value: 'next', child: Text('Play next')),
                const PopupMenuItem(
                  value: 'playlist',
                  child: Text('Add to playlist'),
                ),
                const PopupMenuItem(value: 'dl', child: Text('Download')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
