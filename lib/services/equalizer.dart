import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A named set of band gains (dB), one per [Equalizer.bands] entry.
class EqPreset {
  final String name;
  final List<double> gains;
  const EqPreset(this.name, this.gains);
}

/// 10-band graphic equalizer + preamp + bass boost for the music player.
///
/// It drives mpv's audio filter chain (`af`, libavfilter `equalizer`), so it
/// works on every song, local or YouTube, and keeps working with the screen
/// off. Settings are saved on the device.
class Equalizer extends ChangeNotifier {
  Equalizer._();
  static final Equalizer instance = Equalizer._();

  /// Centre frequencies in Hz.
  static const bands = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
  static const double maxDb = 12;

  static const presets = [
    EqPreset('Flat', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
    EqPreset('Bass Boost', [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
    EqPreset('Bass Reducer', [-6, -5, -4, -2, 0, 0, 0, 0, 0, 0]),
    EqPreset('Treble Boost', [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
    EqPreset('Vocal', [-2, -2, -1, 1, 3, 4, 3, 1, 0, -1]),
    EqPreset('Pop', [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2]),
    EqPreset('Rock', [5, 4, 2, -1, -2, -1, 2, 4, 5, 5]),
    EqPreset('Jazz', [3, 2, 1, 2, -2, -2, 0, 1, 2, 3]),
    EqPreset('Classical', [4, 3, 2, 2, -1, -1, 0, 2, 3, 4]),
    EqPreset('Electronic', [5, 4, 1, 0, -2, 2, 1, 1, 4, 5]),
    EqPreset('Hip-Hop', [5, 4, 1, 3, -1, -1, 1, -1, 2, 3]),
    EqPreset('Acoustic', [4, 4, 3, 1, 2, 2, 3, 3, 3, 2]),
  ];

  bool enabled = false;
  List<double> gains = List.filled(bands.length, 0);
  double preamp = 0; // dB
  double bass = 0; // dB, extra low shelf
  String preset = 'Flat'; // 'Custom' once a band is moved by hand

  SharedPreferences? _prefs;
  Player? _player;
  Timer? _debounce;
  String _applied = '';

  /// Called once with the music player; loads saved settings and applies them.
  Future<void> attach(Player p) async {
    _player = p;
    await _load();
    _apply();
    notifyListeners();
  }

  Future<void> _load() async {
    final p = _prefs ??= await SharedPreferences.getInstance();
    enabled = p.getBool('eq_enabled') ?? false;
    final g = p.getStringList('eq_gains');
    if (g != null && g.length == bands.length) {
      gains = g.map((e) => double.tryParse(e) ?? 0).toList();
    }
    preamp = p.getDouble('eq_pre') ?? 0;
    bass = p.getDouble('eq_bass') ?? 0;
    preset = p.getString('eq_preset') ?? 'Flat';
  }

  Future<void> _save() async {
    final p = _prefs ??= await SharedPreferences.getInstance();
    await p.setBool('eq_enabled', enabled);
    await p.setStringList('eq_gains', gains.map((e) => '$e').toList());
    await p.setDouble('eq_pre', preamp);
    await p.setDouble('eq_bass', bass);
    await p.setString('eq_preset', preset);
  }

  bool get isFlat =>
      preamp == 0 && bass == 0 && gains.every((g) => g.abs() < 0.01);

  // ------------------------------------------------------------- changes
  void setEnabled(bool v) {
    enabled = v;
    _changed(immediate: true);
  }

  void setBand(int i, double db) {
    gains[i] = db.clamp(-maxDb, maxDb).toDouble();
    preset = 'Custom';
    enabled = true;
    _changed();
  }

  void setPreamp(double db) {
    preamp = db;
    enabled = true;
    _changed();
  }

  void setBass(double db) {
    bass = db;
    enabled = true;
    _changed();
  }

  void applyPreset(EqPreset p) {
    gains = List.of(p.gains);
    preset = p.name;
    bass = 0;
    preamp = 0;
    enabled = true;
    _changed(immediate: true);
  }

  void reset() {
    gains = List.filled(bands.length, 0);
    preamp = 0;
    bass = 0;
    preset = 'Flat';
    _changed(immediate: true);
  }

  /// Push to the player now (e.g. when a slider is released).
  void commit() => _changed(immediate: true);

  void _changed({bool immediate = false}) {
    notifyListeners();
    _debounce?.cancel();
    if (immediate) {
      _apply();
    } else {
      // Changing mpv's filter chain restarts it: don't do it on every pixel.
      _debounce = Timer(const Duration(milliseconds: 150), _apply);
    }
    _save();
  }

  // -------------------------------------------------------------- engine
  /// Bass boost is a wide peak at 80 Hz: the phone's libmpv only contains
  /// the plain `equalizer` filter (no `bass`, `volume` or `alimiter`), and a
  /// missing filter makes mpv drop the audio completely.
  List<String> _bands() {
    final parts = <String>[];
    for (var i = 0; i < bands.length; i++) {
      if (gains[i].abs() < 0.01) continue;
      parts.add(
        'equalizer=f=${bands[i]}:t=o:w=1:g=${gains[i].toStringAsFixed(2)}',
      );
    }
    if (bass.abs() > 0.01) {
      parts.add('equalizer=f=80:t=o:w=2:g=${bass.toStringAsFixed(2)}');
    }
    return parts;
  }

  String _filter() {
    if (!enabled || isFlat) return '';
    final parts = _bands();
    if (parts.isEmpty) return '';
    return 'lavfi=[${parts.join(',')}]';
  }

  /// Output level for the player's own volume (1.0 = unchanged). Boosted
  /// bands lower it to keep headroom (no clipping); preamp raises or lowers
  /// it. Done with the player volume because libmpv has no `volume` filter.
  double get gainLinear {
    if (!enabled || isFlat) return 1.0;
    var peak = bass;
    for (var i = 0; i < gains.length; i++) {
      final g = gains[i] + (bands[i] <= 250 ? bass : 0);
      if (g > peak) peak = g;
    }
    if (peak < 0) peak = 0;
    final db = (preamp - peak).clamp(-24.0, 2.0);
    return math.pow(10, db / 20).toDouble();
  }

  /// Re-send the filter to mpv (e.g. after a new song was opened).
  void reapply() {
    _applied = '\u0000';
    _apply();
  }

  void _apply() {
    final native = _player?.platform;
    if (native is NativePlayer) {
      final f = _filter();
      // Never touch mpv's filter chain when the equalizer is off and was
      // never used: it cannot affect normal playback then.
      if (f == _applied) return;
      _applied = f;
      native
          .setProperty('af', f)
          .then((_) async {
            debugPrint('[EQ] af = ${await native.getProperty('af')}');
          })
          .catchError((e) {
            _applied = '\u0000';
            debugPrint('[EQ] could not set filter: $e');
          });
    }
  }
}
