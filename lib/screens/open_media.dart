import 'package:flutter/material.dart';

import '../models/video_item.dart';
import 'audio_player_screen.dart';
import 'player_screen.dart';
import 'youtube_player_screen.dart';

/// Opens the right player:
///  - YouTube (video or audio) -> YouTube player (official embed)
///  - music / [audioOnly] -> audio player
///  - everything else -> video player
void openMedia(
  BuildContext context,
  List<VideoItem> queue,
  int index, {
  bool audioOnly = false,
}) {
  final item = queue[index];
  Widget screen;
  if (item.isYouTube) {
    // YouTube always plays in the official player (video or audio mode).
    // Keep only the YouTube items so next/previous stay in the YT player.
    final yt = queue.where((v) => v.isYouTube).toList();
    screen = YouTubePlayerScreen(
      queue: yt,
      startIndex: yt.indexOf(item),
      audioOnly: audioOnly,
    );
  } else if (audioOnly || item.isAudio) {
    screen = AudioPlayerScreen(queue: queue, startIndex: index);
  } else {
    final local = queue.where((v) => !v.isYouTube).toList();
    screen = PlayerScreen(queue: local, startIndex: local.indexOf(item));
  }
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
}
