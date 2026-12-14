import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/video_item.dart';
import '../services/download_manager.dart';
import '../services/storage.dart';
import '../services/video_library.dart';
import '../utils/format.dart';
import '../widgets/mini_player.dart';
import '../widgets/ui.dart';
import '../widgets/video_tile.dart';
import 'audio_page.dart';
import 'downloads_screen.dart';
import 'open_media.dart';
import 'playlist_screen.dart';
import 'settings_screen.dart';
import 'youtube_page.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const _titles = ['Videos', 'Music', 'YouTube', 'History', 'Playlists'];
  static const _subtitles = [
    'All videos on your phone',
    'Your songs and audio',
    'Search, play, download',
    'Pick up where you left off',
    'Your own lists',
  ];

  Future<void> _openFile() async {
    final res = await FilePicker.pickFiles(type: FileType.any);
    final f = res.firstOrNull;
    if (f?.path == null || !mounted) return;
    const audioExt = {
      'mp3',
      'm4a',
      'aac',
      'wav',
      'flac',
      'ogg',
      'opus',
      'wma',
      'amr',
      'mka',
    };
    final isAudio = audioExt.contains(f!.extension?.toLowerCase());
    final v = VideoItem(
      id: 'file:${f.path}',
      title: f.name,
      path: f.path,
      kind: isAudio ? MediaKind.audio : MediaKind.video,
    );
    openMedia(context, [v], 0);
  }

  @override
  Widget build(BuildContext context) {
    const pages = [
      _VideosPage(),
      AudioPage(),
      YouTubePage(),
      _HistoryPage(),
      PlaylistsPage(),
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              _titles[_tab],
              subtitle: _subtitles[_tab],
              actions: [
                CircleAction(
                  icon: Icons.folder_open_rounded,
                  tooltip: 'Open file',
                  onTap: _openFile,
                ),
                ListenableBuilder(
                  listenable: DownloadManager.instance,
                  builder: (context, _) {
                    final n = DownloadManager.instance.activeCount;
                    return CircleAction(
                      icon: Icons.download_rounded,
                      tooltip: 'Downloads',
                      badge: n > 0 ? Text('$n') : null,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const DownloadsScreen(),
                        ),
                      ),
                    );
                  },
                ),
                CircleAction(
                  icon: Icons.tune_rounded,
                  tooltip: 'Settings',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
                ),
              ],
            ),
            Expanded(
              child: IndexedStack(index: _tab, children: pages),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayer(),
          NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.video_library_outlined),
                selectedIcon: Icon(Icons.video_library_rounded),
                label: 'Videos',
              ),
              NavigationDestination(
                icon: Icon(Icons.library_music_outlined),
                selectedIcon: Icon(Icons.library_music_rounded),
                label: 'Music',
              ),
              NavigationDestination(
                icon: Icon(Icons.smart_display_outlined),
                selectedIcon: Icon(Icons.smart_display_rounded),
                label: 'YouTube',
              ),
              NavigationDestination(
                icon: Icon(Icons.history_rounded),
                selectedIcon: Icon(Icons.history_toggle_off_rounded),
                label: 'History',
              ),
              NavigationDestination(
                icon: Icon(Icons.queue_music_outlined),
                selectedIcon: Icon(Icons.queue_music_rounded),
                label: 'Playlists',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Videos
class _VideosPage extends StatefulWidget {
  const _VideosPage();

  @override
  State<_VideosPage> createState() => _VideosPageState();
}

class _VideosPageState extends State<_VideosPage> {
  bool _loading = true;
  bool _denied = false;
  bool _folderView = false;
  String _query = '';
  List<VideoItem> _videos = [];
  List<AssetPathEntity> _folders = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final ok = await VideoLibrary.requestPermission();
    if (!ok) {
      setState(() {
        _loading = false;
        _denied = true;
      });
      return;
    }
    final vids = await VideoLibrary.loadAll();
    final folders = await VideoLibrary.folders();
    if (!mounted) return;
    setState(() {
      _videos = vids;
      _folders = folders.where((f) => !f.isAll).toList();
      _loading = false;
      _denied = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_denied) {
      return EmptyState(
        icon: Icons.lock_outline_rounded,
        title: 'Permission needed',
        message: 'Allow storage access to show your videos.',
        action: Column(
          children: [
            FilledButton(
              onPressed: PhotoManager.openSetting,
              child: const Text('Open settings'),
            ),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
        ),
      );
    }

    final filtered = _query.isEmpty
        ? _videos
        : _videos
              .where(
                (v) => v.title.toLowerCase().contains(_query.toLowerCase()),
              )
              .toList();

    return ListenableBuilder(
      listenable: Storage.instance,
      builder: (context, _) {
        final last = Storage.instance.lastPlayed;
        return RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            slivers: [
              if (last != null && _query.isEmpty)
                SliverToBoxAdapter(child: ContinueCard(last)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: SearchField(
                    hint: 'Search videos',
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Row(
                    children: [
                      ChoiceChip(
                        avatar: const Icon(Icons.grid_view_rounded, size: 18),
                        label: Text('All  ${_videos.length}'),
                        selected: !_folderView,
                        onSelected: (_) => setState(() => _folderView = false),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: const Icon(Icons.folder_rounded, size: 18),
                        label: Text('Folders  ${_folders.length}'),
                        selected: _folderView,
                        onSelected: (_) => setState(() => _folderView = true),
                      ),
                    ],
                  ),
                ),
              ),
              if (_folderView && _query.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: 1.45,
                        ),
                    itemCount: _folders.length,
                    itemBuilder: (_, i) => _FolderCard(_folders[i]),
                  ),
                )
              else if (filtered.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.videocam_off_rounded,
                    title: 'No videos found',
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.only(top: 4, bottom: 24),
                  sliver: SliverList.builder(
                    itemCount: filtered.length,
                    itemBuilder: (_, i) => VideoTile(
                      video: filtered[i],
                      onTap: () => openMedia(context, filtered, i),
                      onFileChanged: _load,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Big "Continue watching" hero card.
class ContinueCard extends StatelessWidget {
  final VideoItem video;
  const ContinueCard(this.video, {super.key});

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    final saved = Storage.instance.positionOf(video.id);
    final total = Duration(seconds: video.durationSec);
    final progress = total.inMilliseconds > 0
        ? (saved.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final left = total - saved;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Material(
        color: s.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openMedia(context, [video], 0),
          child: AspectRatio(
            aspectRatio: 16 / 8,
            child: Stack(
              fit: StackFit.expand,
              children: [
                LayoutBuilder(
                  builder: (_, c) => VideoThumb(
                    video: video,
                    width: c.maxWidth,
                    height: c.maxHeight,
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xE6000000)],
                      stops: [0.3, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  top: 14,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: s.primary,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'CONTINUE',
                      style: TextStyle(
                        color: s.onPrimary,
                        fontSize: 11,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 80,
                  bottom: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        saved > Duration.zero && total > Duration.zero
                            ? '${formatDuration(saved)} watched  •  '
                                  '${formatDuration(left)} left'
                            : (video.author ?? 'Watch again'),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: s.primary,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: s.primary.withValues(alpha: 0.5),
                          blurRadius: 18,
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      color: s.onPrimary,
                      size: 32,
                    ),
                  ),
                ),
                if (progress > 0)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      backgroundColor: Colors.white24,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FolderCard extends StatelessWidget {
  final AssetPathEntity folder;
  const _FolderCard(this.folder);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = t.colorScheme;
    return Material(
      color: s.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () =>
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => _FolderPage(folder))),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: s.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.folder_rounded, color: s.onPrimaryContainer),
              ),
              const Spacer(),
              Text(
                folder.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              FutureBuilder<int>(
                future: folder.assetCountAsync,
                builder: (_, snap) => Text(
                  '${snap.data ?? '–'} videos',
                  style: t.textTheme.bodySmall?.copyWith(
                    color: s.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FolderPage extends StatefulWidget {
  final AssetPathEntity folder;
  const _FolderPage(this.folder);

  @override
  State<_FolderPage> createState() => _FolderPageState();
}

class _FolderPageState extends State<_FolderPage> {
  late Future<List<VideoItem>> _future = VideoLibrary.loadFolder(widget.folder);

  void _reload() =>
      setState(() => _future = VideoLibrary.loadFolder(widget.folder));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.folder.name)),
      body: FutureBuilder<List<VideoItem>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final vids = snap.data!;
          if (vids.isEmpty) {
            return const EmptyState(
              icon: Icons.folder_off_rounded,
              title: 'This folder is empty',
            );
          }
          return ListenableBuilder(
            listenable: Storage.instance,
            builder: (context, _) => ListView.builder(
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: vids.length,
              itemBuilder: (_, i) => VideoTile(
                video: vids[i],
                onTap: () => openMedia(context, vids, i),
                onFileChanged: _reload,
              ),
            ),
          );
        },
      ),
    );
  }
}

// ----------------------------------------------------------------- History
class _HistoryPage extends StatelessWidget {
  const _HistoryPage();

  @override
  Widget build(BuildContext context) {
    final storage = Storage.instance;
    return ListenableBuilder(
      listenable: storage,
      builder: (context, _) {
        final h = storage.history;
        if (h.isEmpty) {
          return const EmptyState(
            icon: Icons.history_rounded,
            title: 'No history yet',
            message:
                'Everything you watch or listen to shows up here. '
                'Tap an item to continue where you left off.',
          );
        }
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: SectionHeader(
                '${h.length} items',
                trailing: TextButton.icon(
                  icon: const Icon(Icons.delete_sweep_rounded, size: 20),
                  label: const Text('Clear all'),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        icon: const Icon(Icons.delete_sweep_rounded),
                        title: const Text('Clear all history?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Clear'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) storage.clearHistory();
                  },
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 24),
              sliver: SliverList.builder(
                itemCount: h.length,
                itemBuilder: (_, i) => VideoTile(
                  video: h[i],
                  onTap: () => openMedia(context, [h[i]], 0),
                  extraMenu: const [
                    PopupMenuItem(
                      value: 'remove',
                      child: Text('Remove from history'),
                    ),
                  ],
                  onMenu: (v) {
                    if (v == 'remove') storage.removeFromHistory(h[i].id);
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
