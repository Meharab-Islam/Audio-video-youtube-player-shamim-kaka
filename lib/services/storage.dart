import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/video_item.dart';

/// Saves watch history, resume positions and playlists on the device.
class Storage extends ChangeNotifier {
  Storage._();
  static final Storage instance = Storage._();

  static const _kHistory = 'history';
  static const _kPositions = 'positions';
  static const _kPlaylists = 'playlists';
  static const _maxHistory = 100;

  late SharedPreferences _prefs;
  List<VideoItem> _history = [];
  Map<String, int> _positions = {};
  List<Playlist> _playlists = [];

  List<VideoItem> get history => List.unmodifiable(_history);
  List<Playlist> get playlists => List.unmodifiable(_playlists);
  VideoItem? get lastPlayed => _history.isEmpty ? null : _history.first;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _history = _decodeList(_prefs.getString(_kHistory))
        .map((e) => VideoItem.fromJson(e))
        .where((v) => !v.isWhatsApp)
        .toList();
    final pos = _prefs.getString(_kPositions);
    if (pos != null) {
      _positions = Map<String, int>.from(jsonDecode(pos) as Map);
    }
    _playlists = _decodeList(_prefs.getString(_kPlaylists))
        .map((e) => Playlist.fromJson(e))
        .toList();
    for (final p in _playlists) {
      p.videos.removeWhere((v) => v.isWhatsApp);
    }
  }

  List<Map<String, dynamic>> _decodeList(String? raw) {
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  // ---------- Resume position ----------
  Duration positionOf(String id) => Duration(milliseconds: _positions[id] ?? 0);

  Future<void> savePosition(String id, Duration pos, Duration total) async {
    // Finished (or nearly) -> next time start from the beginning.
    final done =
        total > Duration.zero && pos >= total - const Duration(seconds: 3);
    if (done) {
      _positions.remove(id);
    } else {
      _positions[id] = pos.inMilliseconds;
    }
    await _prefs.setString(_kPositions, jsonEncode(_positions));
    notifyListeners();
  }

  // ---------- History ----------
  Future<void> addToHistory(VideoItem v) async {
    if (v.isWhatsApp) return;
    _history.removeWhere((e) => e.id == v.id);
    _history.insert(0, v);
    if (_history.length > _maxHistory) {
      _history = _history.sublist(0, _maxHistory);
    }
    await _saveHistory();
  }

  Future<void> removeFromHistory(String id) async {
    _history.removeWhere((e) => e.id == id);
    await _saveHistory();
  }

  Future<void> clearHistory() async {
    _history.clear();
    await _saveHistory();
  }

  Future<void> _saveHistory() async {
    await _prefs.setString(
      _kHistory,
      jsonEncode(_history.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  /// Removes a deleted file from history, playlists and resume positions.
  Future<void> forget(String id) async {
    _history.removeWhere((e) => e.id == id);
    _positions.remove(id);
    for (final p in _playlists) {
      p.videos.removeWhere((e) => e.id == id);
    }
    await _prefs.setString(_kPositions, jsonEncode(_positions));
    await _saveHistory();
    await _savePlaylists();
  }

  /// Updates the title of a renamed file everywhere it is stored.
  Future<void> renameEverywhere(String id, String title) async {
    VideoItem re(VideoItem v) => v.id == id ? v.copyWith(title: title) : v;
    _history = _history.map(re).toList();
    for (final p in _playlists) {
      for (var i = 0; i < p.videos.length; i++) {
        p.videos[i] = re(p.videos[i]);
      }
    }
    await _saveHistory();
    await _savePlaylists();
  }

  // ---------- Playlists ----------
  Future<void> createPlaylist(String name, {MediaKind? kind}) async {
    if (_playlists.any((p) => p.name == name)) return;
    _playlists.add(Playlist(name: name, kind: kind));
    await _savePlaylists();
  }

  Future<void> renamePlaylist(String oldName, String newName) async {
    final i = _playlists.indexWhere((p) => p.name == oldName);
    if (i < 0) return;
    _playlists[i] = Playlist(
      name: newName,
      videos: _playlists[i].videos,
      kind: _playlists[i].kind,
    );
    await _savePlaylists();
  }

  Future<void> deletePlaylist(String name) async {
    _playlists.removeWhere((p) => p.name == name);
    await _savePlaylists();
  }

  Future<bool> addToPlaylist(String name, VideoItem v) async {
    final p = _playlists.firstWhere((p) => p.name == name);
    if (p.videos.any((e) => e.id == v.id)) return false;
    p.videos.add(v);
    p.kind ??= v.isAudio ? MediaKind.audio : MediaKind.video;
    await _savePlaylists();
    return true;
  }

  Future<void> removeFromPlaylist(String name, String videoId) async {
    _playlists
        .firstWhere((p) => p.name == name)
        .videos
        .removeWhere((e) => e.id == videoId);
    await _savePlaylists();
  }

  Future<void> reorderPlaylist(String name, int oldIndex, int newIndex) async {
    // newIndex is already adjusted for the removed item (onReorderItem).
    final list = _playlists.firstWhere((p) => p.name == name).videos;
    list.insert(newIndex, list.removeAt(oldIndex));
    await _savePlaylists();
  }

  Future<void> _savePlaylists() async {
    await _prefs.setString(
      _kPlaylists,
      jsonEncode(_playlists.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }
}
