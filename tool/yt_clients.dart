import 'package:youtube_explode_dart/youtube_explode_dart.dart';

Future<void> main(List<String> a) async {
  final yt = YoutubeExplode();
  final id = a.isEmpty ? 'ixm4VrEzS_4' : a.first;
  final clients = {
    'tv': YoutubeApiClient.tv,
    'tvSimplyEmbedded': YoutubeApiClient.tvSimplyEmbedded,
    'mediaConnect': YoutubeApiClient.mediaConnect,
    'androidSdkless': YoutubeApiClient.androidSdkless,
    'androidMusic': YoutubeApiClient.androidMusic,
    'safari': YoutubeApiClient.safari,
    'mweb': YoutubeApiClient.mweb,
    'ios': YoutubeApiClient.ios,
    'androidVr': YoutubeApiClient.androidVr,
  };
  for (final e in clients.entries) {
    try {
      final m = await yt.videos.streamsClient
          .getManifest(id, ytClients: [e.value])
          .timeout(const Duration(seconds: 25));
      final au = m.audioOnly.isEmpty ? null : m.audioOnly.withHighestBitrate();
      var ok = 'no-audio';
      if (au != null) {
        final s = yt.videos.streamsClient.get(au);
        var n = 0;
        await for (final c in s.timeout(const Duration(seconds: 20))) {
          n += c.length;
          if (n > 200000) break;
        }
        ok = 'download ${n}B';
      }
      print('${e.key}: OK muxed=${m.muxed.length} audio=${m.audioOnly.length} video=${m.videoOnly.length} $ok');
    } catch (err) {
      print('${e.key}: FAIL ${err.toString().split('\n').first}');
    }
  }
  yt.close();
}
