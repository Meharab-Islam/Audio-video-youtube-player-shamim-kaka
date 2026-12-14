import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/video_item.dart';
import '../services/storage.dart';
import '../services/video_library.dart';
import '../widgets/ui.dart';
import '../widgets/video_tile.dart';
import 'open_media.dart';

/// All music / audio files on the phone.
class AudioPage extends StatefulWidget {
  const AudioPage({super.key});

  @override
  State<AudioPage> createState() => _AudioPageState();
}

class _AudioPageState extends State<AudioPage> {
  bool _loading = true;
  bool _denied = false;
  String _query = '';
  List<VideoItem> _songs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final ok = await VideoLibrary.requestPermission(type: RequestType.audio);
    if (!ok) {
      setState(() {
        _loading = false;
        _denied = true;
      });
      return;
    }
    final songs = await VideoLibrary.loadAudio();
    if (!mounted) return;
    setState(() {
      _songs = songs;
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
        title: 'Permission dorkar',
        message: 'Gaan dekhate audio permission dao.',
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
    final list = _query.isEmpty
        ? _songs
        : _songs
              .where(
                (s) => s.title.toLowerCase().contains(_query.toLowerCase()),
              )
              .toList();
    return ListenableBuilder(
      listenable: Storage.instance,
      builder: (context, _) => RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: SearchField(
                  hint: 'Search songs',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Play all'),
                        onPressed: list.isEmpty
                            ? null
                            : () => openMedia(context, list, 0),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.shuffle_rounded),
                        label: const Text('Shuffle'),
                        onPressed: list.isEmpty
                            ? null
                            : () => openMedia(
                                context,
                                List.of(list)..shuffle(),
                                0,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (list.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.music_off_rounded,
                  title: 'Kono gaan paoa jayni',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.only(bottom: 24),
                sliver: SliverList.builder(
                  itemCount: list.length,
                  itemBuilder: (_, i) => VideoTile(
                    video: list[i],
                    onTap: () => openMedia(context, list, i),
                    onFileChanged: _load,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
