import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/video_item.dart';
import '../services/storage.dart';
import '../services/video_library.dart';
import '../widgets/ui.dart';
import '../widgets/video_tile.dart';
import 'open_media.dart';

class PlaylistsPage extends StatelessWidget {
  const PlaylistsPage({super.key});

  Future<void> _create(BuildContext context) async {
    final kind = await showDialog<MediaKind>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Playlist type'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, MediaKind.video),
            child: const ListTile(
              leading: Icon(Icons.movie_rounded),
              title: Text('Video playlist'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, MediaKind.audio),
            child: const ListTile(
              leading: Icon(Icons.music_note_rounded),
              title: Text('Audio playlist'),
            ),
          ),
        ],
      ),
    );
    if (kind == null || !context.mounted) return;
    final name = await askName(context);
    if (name != null && name.isNotEmpty) {
      Storage.instance.createPlaylist(name, kind: kind);
    }
  }

  @override
  Widget build(BuildContext context) {
    final storage = Storage.instance;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add_rounded),
        label: const Text('New playlist'),
        onPressed: () => _create(context),
      ),
      body: ListenableBuilder(
        listenable: storage,
        builder: (context, _) {
          final lists = storage.playlists;
          if (lists.isEmpty) {
            return const EmptyState(
              icon: Icons.queue_music_rounded,
              title: 'No playlists yet',
              message:
                  'Create a playlist, then open the ⋮ menu of any video or song '
                  'and choose "Add to playlist".',
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 16,
              crossAxisSpacing: 14,
              childAspectRatio: 0.92,
            ),
            itemCount: lists.length,
            itemBuilder: (_, i) => _PlaylistCard(lists[i]),
          );
        },
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  final Playlist p;
  const _PlaylistCard(this.p);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = t.colorScheme;
    final storage = Storage.instance;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PlaylistDetailScreen(name: p.name)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, c) => Stack(
                children: [
                  p.videos.isEmpty
                      ? Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                s.primary,
                                Color.lerp(s.primary, Colors.black, 0.5)!,
                              ],
                            ),
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.queue_music_rounded,
                              size: 44,
                              color: Colors.white,
                            ),
                          ),
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: VideoThumb(
                            video: p.videos.first,
                            width: c.maxWidth,
                            height: c.maxHeight,
                          ),
                        ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.playlist_play_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${p.videos.length}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 4, top: 6),
                  child: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              PopupMenuButton<String>(
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 20,
                  color: s.onSurfaceVariant,
                ),
                onSelected: (v) async {
                  if (v == 'rename') {
                    final n = await askName(
                      context,
                      title: 'Rename playlist',
                      initial: p.name,
                    );
                    if (n != null && n.isNotEmpty) {
                      storage.renamePlaylist(p.name, n);
                    }
                  } else if (v == 'delete') {
                    storage.deletePlaylist(p.name);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class PlaylistDetailScreen extends StatelessWidget {
  final String name;
  const PlaylistDetailScreen({super.key, required this.name});

  @override
  Widget build(BuildContext context) {
    final storage = Storage.instance;
    return ListenableBuilder(
      listenable: storage,
      builder: (context, _) {
        final p = storage.playlists.where((e) => e.name == name).firstOrNull;
        final List<VideoItem> vids = p?.videos ?? [];
        final t = Theme.of(context);
        return Scaffold(
          appBar: AppBar(),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add_rounded),
            label: Text(
              p?.type == MediaKind.audio
                  ? 'Add songs'
                  : p?.type == MediaKind.video
                  ? 'Add videos'
                  : 'Add videos / songs',
            ),
            onPressed: () async {
              final n = await Navigator.of(context).push<int>(
                MaterialPageRoute(
                  fullscreenDialog: true,
                  builder: (_) =>
                      _AddToPlaylistPicker(name: name, type: p?.type),
                ),
              );
              if (n != null && n > 0 && context.mounted) {
                showToast(context, 'Added $n to "$name"');
              }
            },
          ),
          body: vids.isEmpty
              ? const EmptyState(
                  icon: Icons.playlist_add_rounded,
                  title: 'This playlist is empty',
                  message: 'Add videos or songs from their ⋮ menu.',
                )
              : CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: t.textTheme.headlineMedium),
                            Text(
                              '${vids.length} items  •  drag to reorder, '
                              'swipe left to remove',
                              style: t.textTheme.bodySmall?.copyWith(
                                color: t.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    icon: const Icon(Icons.play_arrow_rounded),
                                    label: const Text('Play all'),
                                    onPressed: () =>
                                        openMedia(context, vids, 0),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    icon: const Icon(Icons.shuffle_rounded),
                                    label: const Text('Shuffle'),
                                    onPressed: () => openMedia(
                                      context,
                                      List.of(vids)..shuffle(),
                                      0,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.only(bottom: 96),
                      sliver: SliverReorderableList(
                        itemCount: vids.length,
                        onReorderItem: (o, n) =>
                            storage.reorderPlaylist(name, o, n),
                        itemBuilder: (_, i) => Dismissible(
                          key: ValueKey(vids[i].id),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: t.colorScheme.error,
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 24),
                            child: Icon(
                              Icons.delete_rounded,
                              color: t.colorScheme.onError,
                            ),
                          ),
                          onDismissed: (_) =>
                              storage.removeFromPlaylist(name, vids[i].id),
                          child: Material(
                            color: t.scaffoldBackgroundColor,
                            child: VideoTile(
                              video: vids[i],
                              onTap: () => openMedia(context, vids, i),
                              trailing: ReorderableDragStartListener(
                                index: i,
                                child: const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Icon(Icons.drag_indicator_rounded),
                                ),
                              ),
                            ),
                          ),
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

/// Multi-select picker: tick videos and songs from the phone, add them all.
class _AddToPlaylistPicker extends StatefulWidget {
  final String name;

  /// Which list to show: songs, videos, or both when the type is unknown.
  final MediaKind? type;
  const _AddToPlaylistPicker({required this.name, this.type});

  @override
  State<_AddToPlaylistPicker> createState() => _AddToPlaylistPickerState();
}

class _AddToPlaylistPickerState extends State<_AddToPlaylistPicker> {
  bool _loading = true;
  bool _denied = false;
  List<VideoItem> _videos = [];
  List<VideoItem> _songs = [];
  final Map<String, VideoItem> _picked = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = widget.type;
    final vOk = t == MediaKind.audio
        ? false
        : await VideoLibrary.requestPermission();
    final aOk = t == MediaKind.video
        ? false
        : await VideoLibrary.requestPermission(type: RequestType.audio);
    if (!vOk && !aOk) {
      if (mounted) {
        setState(() {
          _loading = false;
          _denied = true;
        });
      }
      return;
    }
    final videos = vOk ? await VideoLibrary.loadAll() : <VideoItem>[];
    final songs = aOk ? await VideoLibrary.loadAudio() : <VideoItem>[];
    if (!mounted) return;
    setState(() {
      _videos = videos;
      _songs = songs;
      _loading = false;
    });
  }

  Future<void> _done() async {
    final storage = Storage.instance;
    var added = 0;
    for (final v in _picked.values) {
      if (await storage.addToPlaylist(widget.name, v)) added++;
    }
    if (mounted) Navigator.pop(context, added);
  }

  Widget _list(List<VideoItem> items, String empty) {
    if (items.isEmpty) {
      return EmptyState(icon: Icons.search_off_rounded, title: empty);
    }
    final inList = Storage.instance.playlists
        .where((p) => p.name == widget.name)
        .expand((p) => p.videos.map((v) => v.id))
        .toSet();
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final v = items[i];
        final already = inList.contains(v.id);
        return CheckboxListTile(
          value: already || _picked.containsKey(v.id),
          onChanged: already
              ? null
              : (on) => setState(() {
                  if (on == true) {
                    _picked[v.id] = v;
                  } else {
                    _picked.remove(v.id);
                  }
                }),
          controlAffinity: ListTileControlAffinity.trailing,
          secondary: VideoThumb(video: v, width: 72, height: 48),
          title: Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: already ? const Text('Already in playlist') : null,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.type;
    final title = Text(
      t == MediaKind.audio
          ? 'Add songs'
          : t == MediaKind.video
          ? 'Add videos'
          : 'Add to "${widget.name}"',
    );
    final actions = [
      TextButton(
        onPressed: _picked.isEmpty ? null : _done,
        child: Text(_picked.isEmpty ? 'Add' : 'Add (${_picked.length})'),
      ),
    ];
    Widget msg(IconData i, String t, String m) =>
        EmptyState(icon: i, title: t, message: m);
    final denied = msg(
      Icons.lock_outline_rounded,
      'Permission needed',
      'Allow media access to pick items.',
    );
    if (t != null) {
      return Scaffold(
        appBar: AppBar(title: title, actions: actions),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _denied
            ? denied
            : t == MediaKind.audio
            ? _list(_songs, 'No songs found')
            : _list(_videos, 'No videos found'),
      );
    }
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: title,
          actions: actions,
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Videos'),
              Tab(text: 'Songs'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _denied
            ? denied
            : TabBarView(
                children: [
                  _list(_videos, 'No videos found'),
                  _list(_songs, 'No songs found'),
                ],
              ),
      ),
    );
  }
}
