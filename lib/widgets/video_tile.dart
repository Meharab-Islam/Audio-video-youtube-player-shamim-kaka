import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'art_image.dart';
import '../models/video_item.dart';
import '../services/storage.dart';
import '../services/video_library.dart';
import '../utils/format.dart';
import '../screens/downloads_screen.dart';
import '../screens/open_media.dart';
import '../services/download_manager.dart';
import '../services/media_actions.dart';
import 'ui.dart';

class VideoThumb extends StatelessWidget {
  final VideoItem video;
  final double width;
  final double height;
  const VideoThumb({
    super.key,
    required this.video,
    this.width = 110,
    this.height = 66,
  });

  @override
  Widget build(BuildContext context) {
    final saved = Storage.instance.positionOf(video.id);
    final total = Duration(seconds: video.durationSec);
    final progress = total.inMilliseconds > 0
        ? (saved.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (video.thumbUrl != null)
              ArtImage(
                video.thumbUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _placeholder(video),
              )
            else
              FutureBuilder<Uint8List?>(
                future: VideoLibrary.thumbnail(video),
                builder: (_, snap) => snap.data != null
                    ? Image.memory(snap.data!, fit: BoxFit.cover)
                    : _placeholder(video),
              ),
            if (video.durationSec > 0 && width >= 100)
              Positioned(
                right: 5,
                bottom: 7,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    formatDuration(total),
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            if (progress > 0)
              Align(
                alignment: Alignment.bottomCenter,
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 3.5,
                  backgroundColor: Colors.white30,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Widget _placeholder(VideoItem v) => Builder(
  builder: (context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: v.isAudio
              ? [c.primary, Color.lerp(c.primary, Colors.black, 0.45)!]
              : [c.surfaceContainerHigh, c.surfaceContainerHighest],
        ),
      ),
      child: Icon(
        v.isAudio ? Icons.music_note_rounded : Icons.movie_rounded,
        size: 28,
        color: v.isAudio ? Colors.white : c.onSurfaceVariant,
      ),
    );
  },
);

class VideoTile extends StatelessWidget {
  final VideoItem video;
  final VoidCallback onTap;
  final List<PopupMenuEntry<String>> extraMenu;
  final void Function(String)? onMenu;
  final Widget? trailing;

  const VideoTile({
    super.key,
    required this.video,
    required this.onTap,
    this.extraMenu = const [],
    this.onMenu,
    this.trailing,
    this.onFileChanged,
  });

  /// Called after the file was deleted or renamed, so the list can reload.
  final VoidCallback? onFileChanged;

  bool get _isLocal => !video.isYouTube;

  @override
  Widget build(BuildContext context) {
    final saved = Storage.instance.positionOf(video.id);
    final t = Theme.of(context);
    final sub = t.colorScheme.onSurfaceVariant;
    final audioRow = video.isAudio;
    final meta = [
      if (video.author != null) video.author!,
      if (video.isYouTube && video.author == null) 'YouTube',
      if (!video.isYouTube && video.author == null)
        video.isAudio ? 'Audio' : 'Video',
      if (audioRow && video.durationSec > 0)
        formatDuration(Duration(seconds: video.durationSec)),
    ].join('  •  ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 7, 4, 7),
        child: Row(
          children: [
            audioRow
                ? VideoThumb(video: video, width: 60, height: 60)
                : VideoThumb(video: video, width: 136, height: 78),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontSize: 14.5,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (saved > Duration.zero) ...[
                        Tag(
                          formatDuration(saved),
                          icon: Icons.play_arrow_rounded,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall?.copyWith(color: sub),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            trailing ??
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert_rounded, color: sub),
                  onSelected: (v) {
                    if (v == 'playlist') {
                      showAddToPlaylist(context, video);
                    } else if (v == 'yt_audio') {
                      openMedia(context, [video], 0, audioOnly: true);
                    } else if (v == 'dl_video' || v == 'dl_audio') {
                      DownloadManager.instance.start(
                        video,
                        audioOnly: v == 'dl_audio',
                      );
                      showToast(
                        context,
                        'Download started',
                        action: SnackBarAction(
                          label: 'View',
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const DownloadsScreen(),
                            ),
                          ),
                        ),
                      );
                    } else if (v == 'rename') {
                      _rename(context);
                    } else if (v == 'delete') {
                      _delete(context);
                    } else {
                      onMenu?.call(v);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'playlist',
                      child: Text('Add to playlist'),
                    ),
                    if (video.isYouTube) ...[
                      const PopupMenuItem(
                        value: 'yt_audio',
                        child: Text('Play as audio'),
                      ),
                      const PopupMenuItem(
                        value: 'dl_video',
                        child: Text('Download video'),
                      ),
                      const PopupMenuItem(
                        value: 'dl_audio',
                        child: Text('Download audio'),
                      ),
                    ],
                    ...extraMenu,
                    if (_isLocal) ...[
                      const PopupMenuItem(
                        value: 'rename',
                        child: Text('Rename'),
                      ),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          'Delete',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ],
                ),
          ],
        ),
      ),
    );
  }
}

extension on VideoTile {
  Future<void> _rename(BuildContext context) async {
    final dot = video.title.lastIndexOf('.');
    final base = dot > 0 ? video.title.substring(0, dot) : video.title;
    final name = await askName(
      context,
      title: 'Rename',
      initial: base,
      hint: 'New name',
    );
    if (name == null || name.isEmpty || name == base) return;
    try {
      final res = await MediaActions.rename(video, name);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res == null ? 'Rename failed' : 'Renamed to "$res"'),
        ),
      );
      if (res != null) onFileChanged?.call();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Rename failed: $e')));
      }
    }
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_forever, color: Colors.red),
        title: const Text('Delete file?'),
        content: Text(
          '"${video.title}" will be permanently deleted from your phone. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final deleted = await MediaActions.delete(video);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(deleted ? 'Deleted' : 'Delete failed')),
      );
      if (deleted) onFileChanged?.call();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
      }
    }
  }
}

Future<String?> askName(
  BuildContext context, {
  String title = 'New playlist',
  String initial = '',
  String hint = 'Playlist name',
}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

Future<void> showAddToPlaylist(BuildContext context, VideoItem video) async {
  final storage = Storage.instance;
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.7,
        ),
        child: ListenableBuilder(
          listenable: storage,
          builder: (ctx, _) => ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Text(
                  'Save to playlist',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
              ),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: Theme.of(ctx).colorScheme.primary,
                  foregroundColor: Theme.of(ctx).colorScheme.onPrimary,
                  child: const Icon(Icons.add_rounded),
                ),
                title: const Text(
                  'New playlist',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                onTap: () async {
                  final name = await askName(ctx);
                  if (name != null && name.isNotEmpty) {
                    await storage.createPlaylist(
                      name,
                      kind: video.isAudio ? MediaKind.audio : MediaKind.video,
                    );
                    await storage.addToPlaylist(name, video);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      showToast(context, 'Added to "$name"');
                    }
                  }
                },
              ),
              for (final p in storage.playlists)
                ListTile(
                  leading: p.videos.isEmpty
                      ? CircleAvatar(
                          backgroundColor: Theme.of(ctx)
                              .colorScheme
                              .surfaceContainerHigh,
                          child: const Icon(Icons.queue_music_rounded),
                        )
                      : VideoThumb(
                          video: p.videos.first,
                          width: 40,
                          height: 40,
                        ),
                  title: Text(
                    p.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text('${p.videos.length} items'),
                  onTap: () async {
                    final added = await storage.addToPlaylist(p.name, video);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) {
                      showToast(
                        context,
                        added
                            ? 'Added to "${p.name}"'
                            : 'Already in "${p.name}"',
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
