import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'art_image.dart';
import '../screens/audio_player_screen.dart';
import '../services/music_controller.dart';

/// Small "now playing" bar above the bottom navigation. Music keeps going
/// while the user browses; tap to open the full player.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final c = MusicController.instance;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final item = c.item;
        return AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: item == null
              ? const SizedBox(width: double.infinity)
              : _bar(context, c, item.title, item.author, item.thumbUrl),
        );
      },
    );
  }

  Widget _bar(
    BuildContext context,
    MusicController c,
    String title,
    String? author,
    String? thumb,
  ) {
    final s = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final Player p = c.player;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Material(
        color: s.secondaryContainer,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const AudioPlayerScreen.current(),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 4, 6),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 44,
                        height: 44,
                        color: s.primary,
                        child: thumb != null
                            ? ArtImage(
                                thumb,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.music_note_rounded,
                                  color: s.onPrimary,
                                ),
                              )
                            : Icon(
                                Icons.music_note_rounded,
                                color: s.onPrimary,
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            author ?? 'Now playing',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.bodySmall?.copyWith(
                              color: s.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    StreamBuilder<bool>(
                      stream: p.stream.playing,
                      initialData: p.state.playing,
                      builder: (_, snap) => c.ready
                          ? IconButton(
                              tooltip: snap.data == true ? 'Pause' : 'Play',
                              iconSize: 32,
                              icon: Icon(
                                snap.data == true
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                              onPressed: c.playOrPause,
                            )
                          : const Padding(
                              padding: EdgeInsets.all(14),
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                ),
                              ),
                            ),
                    ),
                    IconButton(
                      tooltip: 'Next',
                      icon: const Icon(Icons.skip_next_rounded),
                      onPressed: c.hasNext ? c.next : null,
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: c.stop,
                    ),
                  ],
                ),
              ),
              StreamBuilder<Duration>(
                stream: p.stream.position,
                builder: (_, _) {
                  final total = p.state.duration.inMilliseconds;
                  final v = total <= 0
                      ? 0.0
                      : (p.state.position.inMilliseconds / total).clamp(
                          0.0,
                          1.0,
                        );
                  return LinearProgressIndicator(
                    value: v,
                    minHeight: 3,
                    borderRadius: BorderRadius.zero,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
