import 'package:flutter/material.dart';

import '../services/download_manager.dart';
import '../widgets/ui.dart';
import '../widgets/video_tile.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  String _mb(int b) => '${(b / 1024 / 1024).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final dm = DownloadManager.instance;
    return ListenableBuilder(
      listenable: dm,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Downloads'),
          titleTextStyle: Theme.of(context).textTheme.headlineSmall,
          actions: [
            if (dm.tasks.any((t) => t.status != DownloadStatus.running))
              TextButton(
                onPressed: dm.clearFinished,
                child: const Text('Clear'),
              ),
          ],
        ),
        body: dm.tasks.isEmpty
            ? const EmptyState(
                icon: Icons.download_rounded,
                title: 'Kono download nei',
                message:
                    'YouTube video er ⋮ menu ba watch page theke '
                    '"Download" chapo. File gulo Movies/MediaPlayer ar '
                    'Music/MediaPlayer folder e save hobe.',
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                itemCount: dm.tasks.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final t = dm.tasks[i];
                  final scheme = Theme.of(context).colorScheme;
                  Widget status;
                  Widget action;
                  switch (t.status) {
                    case DownloadStatus.running:
                      status = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: t.progress,
                            minHeight: 6,
                            borderRadius: BorderRadius.circular(3),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            t.total > 0
                                ? '${_mb(t.received)} / ${_mb(t.total)}  •  '
                                      '${((t.progress ?? 0) * 100).toStringAsFixed(0)}%'
                                : 'Starting…',
                          ),
                        ],
                      );
                      action = IconButton(
                        tooltip: 'Cancel',
                        icon: const Icon(Icons.close),
                        onPressed: () => dm.cancel(t),
                      );
                    case DownloadStatus.done:
                      status = Text(
                        'Saved: ${t.savedAs}',
                        style: TextStyle(color: scheme.primary),
                      );
                      action = Icon(Icons.check_circle, color: scheme.primary);
                    case DownloadStatus.failed:
                      status = Text(
                        'Failed: ${t.error}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: scheme.error),
                      );
                      action = IconButton(
                        tooltip: 'Retry',
                        icon: const Icon(Icons.refresh),
                        onPressed: () => dm.retry(t),
                      );
                    case DownloadStatus.cancelled:
                      status = const Text('Cancelled');
                      action = IconButton(
                        tooltip: 'Retry',
                        icon: const Icon(Icons.refresh),
                        onPressed: () => dm.retry(t),
                      );
                  }
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          VideoThumb(video: t.video, width: 96, height: 56),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      t.audioOnly
                                          ? Icons.headphones
                                          : Icons.movie,
                                      size: 16,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        t.video.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                status,
                              ],
                            ),
                          ),
                          action,
                        ],
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
