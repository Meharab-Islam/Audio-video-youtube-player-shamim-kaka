import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/home_screen.dart';
import 'services/artwork.dart';
import 'services/background_audio.dart';
import 'services/settings.dart';
import 'services/storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await Storage.instance.init();
  await AppSettings.instance.init();
  await BackgroundAudio.init();
  await Artwork.init();
  AppSettings.instance.applySystemUi();
  // The app is portrait only; just the video players turn sideways.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const MediaApp());
}

class MediaApp extends StatefulWidget {
  const MediaApp({super.key});

  @override
  State<MediaApp> createState() => _MediaAppState();
}

class _MediaAppState extends State<MediaApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back to the app: hide the system bars again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AppSettings.instance.applySystemUi();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettings.instance;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => MaterialApp(
        title: 'Vplayer',
        debugShowCheckedModeBanner: false,
        themeMode: s.themeMode,
        theme: s.theme(Brightness.light),
        darkTheme: s.theme(Brightness.dark),
        home: const HomeScreen(),
      ),
    );
  }
}
