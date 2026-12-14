import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';

/// App look & feel settings, saved on the device.
class AppSettings extends ChangeNotifier {
  AppSettings._();
  static final AppSettings instance = AppSettings._();

  static const colors = AppTheme.accents;

  late SharedPreferences _prefs;
  ThemeMode themeMode = ThemeMode.dark;
  Color seed = const Color(0xFFFF5A36);
  bool fullScreen = true;
  bool autoPlayNext = true;
  bool rememberBrightness = false;
  double? savedBrightness;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    themeMode = ThemeMode.values[_prefs.getInt('themeMode') ?? 2];
    seed = Color(_prefs.getInt('seed') ?? 0xFFFF5A36);
    fullScreen = _prefs.getBool('fullScreen') ?? true;
    autoPlayNext = _prefs.getBool('autoPlayNext') ?? true;
    rememberBrightness = _prefs.getBool('rememberBrightness') ?? false;
    savedBrightness = _prefs.getDouble('brightness');
  }

  /// Hides the status bar and navigation bar (swipe from edge to peek).
  void applySystemUi() {
    SystemChrome.setEnabledSystemUIMode(
      fullScreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
  }

  Future<void> setThemeMode(ThemeMode m) async {
    themeMode = m;
    await _prefs.setInt('themeMode', m.index);
    notifyListeners();
  }

  Future<void> setSeed(Color c) async {
    seed = c;
    await _prefs.setInt('seed', c.toARGB32());
    notifyListeners();
  }

  Future<void> setFullScreen(bool v) async {
    fullScreen = v;
    await _prefs.setBool('fullScreen', v);
    applySystemUi();
    notifyListeners();
  }

  Future<void> setAutoPlayNext(bool v) async {
    autoPlayNext = v;
    await _prefs.setBool('autoPlayNext', v);
    notifyListeners();
  }

  Future<void> setRememberBrightness(bool v) async {
    rememberBrightness = v;
    await _prefs.setBool('rememberBrightness', v);
    notifyListeners();
  }

  Future<void> saveBrightness(double b) async {
    savedBrightness = b;
    await _prefs.setDouble('brightness', b);
  }

  ThemeData theme(Brightness b) => AppTheme.build(seed, b);
}
