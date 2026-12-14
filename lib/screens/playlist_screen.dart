import 'package:flutter/material.dart';

import '../models/video_item.dart';
import '../services/storage.dart';
import '../widgets/ui.dart';
import '../widgets/video_tile.dart';
import 'open_media.dart';

class PlaylistsPage extends StatelessWidget {
  const PlaylistsPage({super.key});

  Future<void> _create(BuildContext context) async {
    final name = await askName(context);
    if (name != null && name.isNotEmpty) Storage.instance.createPlaylist(name);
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
                      padding: const EdgeInsets.only(bottom: 24),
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
