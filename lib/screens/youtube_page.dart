import 'package:flutter/material.dart';

import '../models/video_item.dart';
import '../services/storage.dart';
import '../services/youtube_service.dart';
import '../widgets/ui.dart';
import '../widgets/video_tile.dart';
import 'open_media.dart';

/// Search YouTube (or paste a link) and play as video or audio.
class YouTubePage extends StatefulWidget {
  const YouTubePage({super.key});

  @override
  State<YouTubePage> createState() => _YouTubePageState();
}

class _YouTubePageState extends State<YouTubePage> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  List<VideoItem> _results = [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _audioMode = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) {
        _loadMore();
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await YouTubeService.search(q);
      if (mounted) setState(() => _results = r);
    } catch (e) {
      if (mounted) setState(() => _error = 'Internet connection check koro.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _loading || _results.isEmpty) return;
    _loadingMore = true;
    try {
      final more = await YouTubeService.nextPage();
      if (mounted && more.isNotEmpty) {
        setState(() => _results = [..._results, ...more]);
      }
    } catch (_) {
    } finally {
      _loadingMore = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: SearchField(
            hint: 'Search ba link paste koro',
            controller: _ctrl,
            onSubmitted: (_) => _search(),
            trailing: IconButton(
              icon: const Icon(Icons.arrow_forward_rounded),
              onPressed: _search,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.smart_display_rounded, size: 18),
                label: const Text('Video'),
                selected: !_audioMode,
                onSelected: (_) => setState(() => _audioMode = false),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                avatar: const Icon(Icons.headphones_rounded, size: 18),
                label: const Text('Audio only'),
                selected: _audioMode,
                onSelected: (_) => setState(() => _audioMode = true),
              ),
            ],
          ),
        ),
        Expanded(child: _body()),
      ],
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return EmptyState(
        icon: Icons.wifi_off_rounded,
        title: 'Search hoyni',
        message: _error,
        action: FilledButton(onPressed: _search, child: const Text('Retry')),
      );
    }
    if (_results.isEmpty) {
      return const EmptyState(
        icon: Icons.smart_display_rounded,
        title: 'Ki dekhte chao?',
        message:
            'Gaan, video ba channel er naam likhe search koro, '
            'ba YouTube link paste koro.\n'
            '"Audio only" dile shudhu sound cholbe, data kom lagbe.',
      );
    }
    return ListenableBuilder(
      listenable: Storage.instance,
      builder: (context, _) => ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.only(top: 4, bottom: 24),
        itemCount: _results.length,
        itemBuilder: (_, i) => VideoTile(
          video: _results[i],
          onTap: () => openMedia(context, _results, i, audioOnly: _audioMode),
        ),
      ),
    );
  }
}
